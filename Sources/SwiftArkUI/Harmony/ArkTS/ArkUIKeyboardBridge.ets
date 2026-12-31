import inputMethod from '@ohos.inputMethod';
import { UIContext, window } from '@kit.ArkUI';

export interface ArkUIKeyboardNativeBridge {
  onKeyboardHeightChange(heightVp: number, viewportWidthVp: number, viewportHeightVp: number): number;
  setDismissKeyboardCallback(callback?: () => void): void;
}

/** Clears ArkUI input focus and closes the active HarmonyOS soft keyboard session. */
export function dismissArkUISoftKeyboard(uiContext: UIContext): void {
  try {
    uiContext.getFocusController().clearFocus();
  } catch (_err) {
  }
  try {
    inputMethod.getController().stopInputSession().catch(() => {});
  } catch (_err) {
  }
}

/**
 * Attaches HarmonyOS `window.on('keyboardHeightChange')` and registers the
 * Swift-to-ArkUI soft keyboard dismissal hook. Returns a cleanup closure.
 */
export function attachArkUIKeyboardBridge(
  win: window.Window,
  uiContext: UIContext,
  nativeBridge: ArkUIKeyboardNativeBridge,
  getViewportSizeVp: () => [number, number]
): () => void {
  const onHeightChange = (heightPx: number): void => {
    const heightVp = heightPx > 0 ? uiContext.px2vp(heightPx) : 0;
    const size = getViewportSizeVp();
    nativeBridge.onKeyboardHeightChange(
      Number.isFinite(heightVp) ? Math.max(0, heightVp) : 0,
      Number.isFinite(size[0]) ? Math.max(0, size[0]) : 0,
      Number.isFinite(size[1]) ? Math.max(0, size[1]) : 0
    );
  };

  nativeBridge.setDismissKeyboardCallback(() => {
    dismissArkUISoftKeyboard(uiContext);
  });

  try {
    win.on('keyboardHeightChange', onHeightChange);
  } catch (_err) {
  }

  return (): void => {
    try {
      win.off('keyboardHeightChange', onHeightChange);
    } catch (_err) {
    }
    nativeBridge.setDismissKeyboardCallback(undefined);
  };
}
