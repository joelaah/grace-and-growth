import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('SanctumAudio')
external JSObject? get _sanctumAudio;

/// Web implementation interfacing with `window.SanctumAudio` Web Audio synthesizer.
void startPadWeb(double volume) {
  try {
    final audio = _sanctumAudio;
    if (audio != null && audio.has('startPad')) {
      audio.callMethod('startPad'.toJS, volume.toJS);
    }
  } catch (_) {}
}

/// Web implementation stopping `window.SanctumAudio` ambient drone.
void stopPadWeb(bool smooth) {
  try {
    final audio = _sanctumAudio;
    if (audio != null && audio.has('stopPad')) {
      audio.callMethod('stopPad'.toJS, smooth.toJS);
    }
  } catch (_) {}
}
