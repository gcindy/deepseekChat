import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../providers/attachment_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/composer_provider.dart';
import '../providers/settings_provider.dart';
import '../../voice/providers/tts_provider.dart';
import '../../voice/widgets/voice_recording_sheet.dart';
import 'attachment_picker.dart';

/// Floating rounded composer: attachments + toggles + multiline field.
class ChatInputBar extends ConsumerStatefulWidget {
  const ChatInputBar({super.key});

  @override
  ConsumerState<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends ConsumerState<ChatInputBar> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _focusNode = FocusNode(onKeyEvent: _onKeyEvent)
      ..addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  /// Enter sends; Shift+Enter inserts a newline. Ignores Enter while IME composing.
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (_controller.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }

    final composer = ref.read(composerProvider);
    final attachments = ref.read(attachmentProvider);
    final isGenerating = ref.read(chatProvider).isGenerating;
    final canSend = !isGenerating && attachments.canSendWithText(composer.text);
    if (canSend) {
      _onSend();
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _onMic() async {
    if (!ref.read(settingsProvider).hasApiKey) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在设置中配置 DeepSeek API Key')),
      );
      return;
    }

    await ref.read(ttsProvider.notifier).stop();
    if (!mounted) return;

    _focusNode.unfocus();
    final transcript = await VoiceRecordingSheet.show(context);
    if (!mounted || transcript == null || transcript.isEmpty) return;

    final current = _controller.text;
    final next = current.isEmpty
        ? transcript
        : (current.endsWith(' ') || current.endsWith('\n')
              ? '$current$transcript'
              : '$current $transcript');
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    ref.read(composerProvider.notifier).setText(next);
  }

  Future<void> _onSend() async {
    final composer = ref.read(composerProvider);
    final attachments = ref.read(attachmentProvider);
    if (!attachments.canSendWithText(composer.text)) return;

    final chat = ref.read(chatProvider);
    if (chat.isGenerating) return;

    if (!ref.read(settingsProvider).hasApiKey) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在设置中配置 DeepSeek API Key')),
      );
      return;
    }

    await ref.read(ttsProvider.notifier).stop();

    final text = composer.text;
    ref.read(composerProvider.notifier).clear();
    _controller.clear();
    await ref.read(chatProvider.notifier).sendMessage(text);
  }

  @override
  Widget build(BuildContext context) {
    final composer = ref.watch(composerProvider);
    final attachments = ref.watch(attachmentProvider);
    final isGenerating = ref.watch(chatProvider.select((s) => s.isGenerating));
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final canSend = !isGenerating && attachments.canSendWithText(composer.text);
    final focused = _focusNode.hasFocus;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppConstants.chatContentMaxWidth,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + bottomInset),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: focused ? AppColors.primary : AppColors.border,
                width: focused ? 1.5 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: focused ? 0.08 : 0.05),
                  blurRadius: focused ? 20 : 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AttachmentPreviewBar(),
                  TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    minLines: 1,
                    maxLines: 6,
                    textInputAction: TextInputAction.newline,
                    onTapOutside: (_) => _focusNode.unfocus(),
                    onChanged: (value) {
                      ref.read(composerProvider.notifier).setText(value);
                    },
                    decoration: const InputDecoration(
                      hintText: '给 DeepSeekChat 发送消息',
                      hintStyle: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 15,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 6,
                      ),
                    ),
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.45,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _ToggleCapsule(
                              label: '深度思考',
                              icon: Icons.psychology_alt_outlined,
                              active: composer.deepThinkEnabled,
                              activeColor: AppColors.deepThink,
                              onTap: () {
                                ref
                                    .read(composerProvider.notifier)
                                    .toggleDeepThink();
                              },
                            ),
                            _ToggleCapsule(
                              label: '智能搜索',
                              icon: Icons.travel_explore_outlined,
                              active: composer.webSearchEnabled,
                              activeColor: AppColors.webSearch,
                              onTap: () {
                                ref
                                    .read(composerProvider.notifier)
                                    .toggleWebSearch();
                              },
                            ),
                            _ToggleCapsule(
                              label: '阅读链接',
                              icon: Icons.link_outlined,
                              active: composer.readUrlEnabled,
                              activeColor: AppColors.readUrl,
                              onTap: () {
                                ref
                                    .read(composerProvider.notifier)
                                    .toggleReadUrl();
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _RoundIconButton(
                        tooltip: '附件',
                        icon: Icons.add,
                        onPressed: isGenerating
                            ? null
                            : () {
                                _focusNode.unfocus();
                                AttachmentPicker.show(context, ref);
                              },
                      ),
                      const SizedBox(width: 4),
                      if (isGenerating)
                        _RoundIconButton(
                          tooltip: '停止生成',
                          icon: Icons.stop_rounded,
                          filled: true,
                          onPressed: () {
                            ref.read(chatProvider.notifier).stopGeneration();
                          },
                        )
                      else if (canSend)
                        _RoundIconButton(
                          tooltip: '发送',
                          icon: Icons.arrow_upward_rounded,
                          filled: true,
                          onPressed: _onSend,
                        )
                      else
                        _RoundIconButton(
                          tooltip: '语音输入',
                          icon: Icons.mic_none_rounded,
                          onPressed: _onMic,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToggleCapsule extends StatelessWidget {
  const _ToggleCapsule({
    required this.label,
    required this.icon,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? activeColor : AppColors.textSecondary;
    final bg = active
        ? activeColor.withValues(alpha: 0.16)
        : AppColors.inputFill;
    final borderColor = active
        ? activeColor.withValues(alpha: 0.45)
        : Colors.transparent;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.filled = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: filled ? AppColors.primary : AppColors.inputFill,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              icon,
              size: 18,
              color: filled
                  ? Colors.white
                  : (enabled ? AppColors.textPrimary : AppColors.textSecondary),
            ),
          ),
        ),
      ),
    );
  }
}
