import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import nativeArkUI from 'libswiftarkuimvp.so';
import {
  ArkUIToolkitRoot,
  ArkUIWireStore,
  KIND_THEME,
  PROP_BACKGROUND_PRIMARY,
  PROP_DARK_MODE,
  WireNode,
  argbToHex,
  getArkUIHostSchemaJson
} from './GeneratedArkUIDispatcher';

@Entry
@Component
struct Index {
  private readonly store: ArkUIWireStore = new ArkUIWireStore();
  @State private revision: number = 0;
  @State private mountError: string = '';
  @State private pageBgColor: string = '#FFF2F4F8';
  @State private pageContentColor: string = '#FF182431';
  private lastBarKey: string = '';

  aboutToAppear(): void {
    const hostSchemaJson: string = getArkUIHostSchemaJson();
    const swiftSchemaJson: string = nativeArkUI.getSwiftSchemaJson();
    if (!this.store.validateHandshake(swiftSchemaJson)) {
      this.mountError = this.store.terminationError;
      this.revision += 1;
      hilog.error(0x0000, 'SwiftArkUIGallery', 'Handshake failed: %{public}s', this.mountError);
      return;
    }

    const err: string = nativeArkUI.mount(hostSchemaJson, (batchJson: string) => {
      this.applyIncomingBatch(batchJson);
    });
    if (err.length > 0) {
      this.mountError = err;
      hilog.error(0x0000, 'SwiftArkUIGallery', 'Mount error: %{public}s', err);
    }
  }

  aboutToDisappear(): void {
    nativeArkUI.unmount();
  }

  private syncThemeChrome(): void {
    const root: WireNode | null = this.store.root;
    if (root === null || root.kindId !== KIND_THEME) {
      return;
    }
    let dark: boolean = false;
    let bgHex: string = '#FFF2F4F8';
    for (let i: number = 0; i < root.props.length; i++) {
      const p = root.props[i];
      if (p.propId === PROP_DARK_MODE && p.value.t === 'bool') {
        dark = p.value.b;
      } else if (p.propId === PROP_BACKGROUND_PRIMARY && p.value.t === 'color') {
        bgHex = argbToHex(p.value.c);
      }
    }
    this.pageBgColor = bgHex;
    this.pageContentColor = dark ? '#FFF2F5FA' : '#FF182431';
    const barKey: string = (dark ? '1:' : '0:') + bgHex;
    if (barKey === this.lastBarKey) {
      return;
    }
    this.lastBarKey = barKey;
    try {
      if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
        const hostCtx: common.Context | undefined = this.getUIContext().getHostContext();
        if (hostCtx !== undefined) {
          window.getLastWindow(hostCtx).then((win: window.Window) => {
            const contentHex: string = dark ? '#FFFFFFFF' : '#FF000000';
            win.setWindowBackgroundColor(bgHex);
            win.setWindowSystemBarProperties({
              statusBarColor: bgHex,
              navigationBarColor: bgHex,
              statusBarContentColor: contentHex,
              navigationBarContentColor: contentHex
            }).catch(() => {});
          }).catch(() => {});
        }
      }
    } catch (_err) {
      // Best-effort system chrome synchronization.
    }
  }

  private applyIncomingBatch(batchJson: string): void {
    const applied: boolean = this.store.applyBatchJson(batchJson);
    if (!applied && this.store.terminationError.length > 0) {
      this.mountError = this.store.terminationError;
      hilog.error(0x0000, 'SwiftArkUIGallery', 'Batch rejected: %{public}s', this.mountError);
    }
    this.syncThemeChrome();
    this.revision += 1;
  }

  private handleEvent(eventJson: string): void {
    const status: number = nativeArkUI.dispatchEvent(eventJson);
    if (status < 0) {
      hilog.warn(0x0000, 'SwiftArkUIGallery', 'Event dispatch failed (status=%{public}d)', status);
    }
  }

  build() {
    Column() {
      if (this.mountError.length > 0) {
        Text(this.mountError)
          .fontColor('#FFB3261E')
          .fontSize(14)
          .padding(16)
      } else {
        ArkUIToolkitRoot({
          store: this.store,
          revision: this.revision,
          isRTL: false,
          contentColor: this.pageContentColor,
          onEventJson: (eventJson: string) => {
            this.handleEvent(eventJson);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.pageBgColor)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
