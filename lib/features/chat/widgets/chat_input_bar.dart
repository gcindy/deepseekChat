import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../providers/attachment_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/composer_provider.dart';
import '../providers/cost_estimate_provider.dart';
import '../providers/settings_provider.dart';
import '../services/clipboard_paste.dart';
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
  bool _pasteInFlight = false;
  bool _pasteHandledByKey = false;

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
  /// Cmd/Ctrl+V: files/images attach; plain text inserts into the field.
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final isPasteKey = event.logicalKey == LogicalKeyboardKey.keyV &&
        (HardwareKeyboard.instance.isMetaPressed ||
            HardwareKeyboard.instance.isControlPressed);
    if (isPasteKey) {
      _pasteHandledByKey = true;
      unawaited(
        _handlePaste().whenComplete(() {
          _pasteHandledByKey = false;
        }),
      );
      return KeyEventResult.handled;
    }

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

  void _insertTextAtSelection(String text) {
    final value = _controller.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final next = value.text.replaceRange(start, end, text);
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    ref.read(composerProvider.notifier).setText(next);
  }

  Future<void> _handlePaste() async {
    if (_pasteInFlight || ref.read(chatProvider).isGenerating) return;
    _pasteInFlight = true;
    try {
      final pasted = await readComposerPaste();
      if (!mounted) return;

      // Plain text always goes into the composer — never as a .txt attachment.
      if (pasted.hasText) {
        _insertTextAtSelection(pasted.text!);
      }

      if (pasted.hasBlockedFiles && !pasted.hasFiles) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '无法读取粘贴的文件（${pasted.blockedFileNames.take(2).join('、')}）。'
              '请用左下角 + 选择文件上传。',
            ),
          ),
        );
      }

      if (pasted.hasFiles) {
        final needsUpload = pasted.files.any((f) {
          if (_isSyntheticTextAttachment(f.name)) return false;
          return !f.mimeType.startsWith('image/');
        });
        if (needsUpload && !ref.read(settingsProvider).hasApiKey) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('请先在设置中配置 DeepSeek API Key')),
          );
        }

        final notifier = ref.read(attachmentProvider.notifier);
        for (final file in pasted.files) {
          if (_isSyntheticTextAttachment(file.name)) continue;
          await notifier.addFromBytes(
            name: file.name,
            bytes: file.bytes,
            mimeType: file.mimeType,
          );
        }

        if (!mounted) return;
        final failed = ref
            .read(attachmentProvider)
            .items
            .where((a) => a.hasFailed)
            .toList();
        if (failed.isNotEmpty) {
          final msg = failed.first.errorMessage ?? '附件处理失败';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg)),
          );
        }
      }
    } catch (e, st) {
      // ignore: avoid_print
      print('composer paste failed: $e\n$st');
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text;
      if (mounted && text != null && text.isNotEmpty) {
        _insertTextAtSelection(text);
      }
    } finally {
      _pasteInFlight = false;
    }
  }

  bool _isSyntheticTextAttachment(String name) {
    final lower = name.toLowerCase();
    return lower.startsWith('pasted_file_') && lower.endsWith('.txt');
  }

  Future<void> _onContentInserted(KeyboardInsertedContent content) async {
    final bytes = content.data;
    if (bytes == null || bytes.isEmpty) return;
    final mime = content.mimeType;
    final ext = switch (mime) {
      'image/png' => 'png',
      'image/jpeg' => 'jpg',
      'image/gif' => 'gif',
      'image/webp' => 'webp',
      _ => 'bin',
    };
    final nameFromUri = Uri.tryParse(content.uri)?.pathSegments.lastOrNull;
    final name = (nameFromUri != null && nameFromUri.isNotEmpty)
        ? nameFromUri
        : 'pasted_image_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await ref.read(attachmentProvider.notifier).addFromBytes(
          name: name,
          bytes: bytes,
          mimeType: mime,
        );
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
    final costEstimate = ref.watch(costEstimateProvider);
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
              color: AppColors.of(context).surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: focused ? AppColors.primary : AppColors.of(context).border,
                width: focused ? 1.5 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: AppColors.of(context).isDark
                        ? (focused ? 0.45 : 0.28)
                        : (focused ? 0.08 : 0.05),
                  ),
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
                  Actions(
                    actions: <Type, Action<Intent>>{
                      PasteTextIntent: CallbackAction<PasteTextIntent>(
                        onInvoke: (intent) {
                          if (_pasteHandledByKey || _pasteInFlight) {
                            return null;
                          }
                          unawaited(_handlePaste());
                          return null;
                        },
                      ),
                    },
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      minLines: 1,
                      maxLines: 6,
                      textInputAction: TextInputAction.newline,
                      onTapOutside: (_) => _focusNode.unfocus(),
                      onChanged: (value) {
                        ref.read(composerProvider.notifier).setText(value);
                      },
                      contentInsertionConfiguration:
                          ContentInsertionConfiguration(
                        allowedMimeTypes: const [
                          'image/png',
                          'image/jpeg',
                          'image/gif',
                          'image/webp',
                        ],
                        onContentInserted: _onContentInserted,
                      ),
                      contextMenuBuilder: (context, editableTextState) {
                        final items = <ContextMenuButtonItem>[
                          for (final item
                              in editableTextState.contextMenuButtonItems)
                            if (item.type == ContextMenuButtonType.paste)
                              ContextMenuButtonItem(
                                onPressed: () {
                                  editableTextState.hideToolbar();
                                  unawaited(_handlePaste());
                                },
                                type: ContextMenuButtonType.paste,
                              )
                            else
                              item,
                        ];
                        if (!items.any(
                          (e) => e.type == ContextMenuButtonType.paste,
                        )) {
                          items.add(
                            ContextMenuButtonItem(
                              onPressed: () {
                                editableTextState.hideToolbar();
                                unawaited(_handlePaste());
                              },
                              type: ContextMenuButtonType.paste,
                            ),
                          );
                        }
                        return AdaptiveTextSelectionToolbar.buttonItems(
                          anchors: editableTextState.contextMenuAnchors,
                          buttonItems: items,
                        );
                      },
                      decoration: InputDecoration(
                        hintText: '给 DeepSeekChat 发送消息',
                        hintStyle: TextStyle(
                          color: AppColors.of(context).textSecondary,
                          fontSize: 15,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                      ),
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.45,
                        color: AppColors.of(context).textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (costEstimate != null) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 6),
                        child: Text(
                          costEstimate.shortLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.of(context).textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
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
    final fg = active ? activeColor : AppColors.of(context).textSecondary;
    final bg = active
        ? activeColor.withValues(alpha: 0.16)
        : AppColors.of(context).inputFill;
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
        color: filled ? AppColors.primary : AppColors.of(context).inputFill,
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
                  : (enabled ? AppColors.of(context).textPrimary : AppColors.of(context).textSecondary),
            ),
          ),
        ),
      ),
    );
  }
}
