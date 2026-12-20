// Copyright (C) 2026 Toit contributors.
import 'dart:js_interop';

@JS('trioOnOnline')
external void _onOnline(JSFunction? listener);
@JS('trioOfflineReady')
external bool _offlineReady();

void onOnline(void Function()? callback) {
  try {
    _onOnline(callback?.toJS);
  } catch (_) {
    /* Older cached install.js. */
  }
}

bool offlineReady() {
  try {
    return _offlineReady();
  } catch (_) {
    return false;
  }
}

extension type _LocalStorage(JSObject _) implements JSObject {
  external String? getItem(String key);
}

@JS('localStorage')
external _LocalStorage get _localStorage;

@JS('window.open')
external JSAny? _open(String url, String target, String features);

String? reviewInboxKey() {
  try {
    return _localStorage.getItem('trio.merge-review-key');
  } catch (_) {
    return null;
  }
}

void openReviewInbox() {
  _open('/players/merge-admin', '_blank', 'noopener');
}
