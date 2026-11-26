import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/message_search.dart';
import 'chat_provider.dart';

class MessageSearchState {
  const MessageSearchState({
    this.isOpen = false,
    this.query = '',
    this.hits = const [],
    this.activeIndex = -1,
  });

  /// Sidebar search panel visible.
  final bool isOpen;
  final String query;
  final List<MessageSearchHit> hits;

  /// Selected result; drives transcript highlight + jump. `-1` = none.
  final int activeIndex;

  MessageSearchHit? get activeHit {
    if (activeIndex < 0 || activeIndex >= hits.length) return null;
    return hits[activeIndex];
  }

  bool get hasHighlight => activeHit != null;

  bool isActiveMessage(String messageId) {
    final hit = activeHit;
    return hit != null && hit.messageId == messageId;
  }

  MessageSearchState copyWith({
    bool? isOpen,
    String? query,
    List<MessageSearchHit>? hits,
    int? activeIndex,
  }) {
    return MessageSearchState(
      isOpen: isOpen ?? this.isOpen,
      query: query ?? this.query,
      hits: hits ?? this.hits,
      activeIndex: activeIndex ?? this.activeIndex,
    );
  }
}

class MessageSearchNotifier extends Notifier<MessageSearchState> {
  @override
  MessageSearchState build() => const MessageSearchState();

  void open() {
    if (state.isOpen) return;
    state = state.copyWith(isOpen: true);
    _recompute();
  }

  void close() {
    if (!state.isOpen && state.query.isEmpty && state.hits.isEmpty) return;
    state = const MessageSearchState();
  }

  /// Close the panel but keep the active hit highlighted in the transcript.
  void dismissPanel() {
    if (!state.isOpen) return;
    state = state.copyWith(isOpen: false);
  }

  void toggle() {
    if (state.isOpen) {
      close();
    } else {
      open();
    }
  }

  void setQuery(String query) {
    if (query == state.query) return;
    state = state.copyWith(query: query, activeIndex: -1);
    _recompute();
  }

  /// Open the chosen result (and jump when it points at a message).
  void selectHit(int index) {
    if (index < 0 || index >= state.hits.length) return;
    state = state.copyWith(activeIndex: index, isOpen: false);
    _jumpToActive();
  }

  void clearHighlight() {
    if (!state.hasHighlight && state.hits.isEmpty) return;
    state = state.copyWith(activeIndex: -1, hits: const [], query: '');
  }

  void refresh() {
    if (!state.isOpen || state.query.trim().isEmpty) return;
    _recompute();
  }

  void _recompute() {
    final chat = ref.read(chatProvider);
    final hits = MessageSearch.search(
      sessions: chat.sessions,
      query: state.query,
    );
    final active = state.activeIndex;
    final clamped = (active >= 0 && active < hits.length) ? active : -1;
    state = state.copyWith(hits: hits, activeIndex: clamped);
  }

  void _jumpToActive() {
    final hit = state.activeHit;
    if (hit == null) return;
    final messageId = hit.messageId;
    if (messageId == null || messageId.isEmpty) {
      ref.read(chatProvider.notifier).selectSession(hit.sessionId);
      return;
    }
    ref.read(chatProvider.notifier).revealAndJumpToMessage(
          sessionId: hit.sessionId,
          messageId: messageId,
        );
  }
}

final messageSearchProvider =
    NotifierProvider<MessageSearchNotifier, MessageSearchState>(
  MessageSearchNotifier.new,
);
