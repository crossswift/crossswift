import { hilog } from '@kit.PerformanceAnalysisKit';
import nativeArkUI from 'libswiftarkuimvp.so';
import {
  ArkUIToolkitRoot,
  ArkUIWireStore,
  getArkUIHostSchemaJson
} from './GeneratedArkUIDispatcher';

@Entry
@Component
struct Index {
  private readonly store: ArkUIWireStore = new ArkUIWireStore();
  @State private revision: number = 0;
  @State private mountError: string = '';

  aboutToAppear(): void {
    const hostSchemaJson: string = getArkUIHostSchemaJson();
    const swiftSchemaJson: string = nativeArkUI.getSwiftSchemaJson();
    if (!this.store.validateHandshake(swiftSchemaJson)) {
      this.mountError = this.store.terminationError;
      this.revision += 1;
      hilog.error(0x0000, 'SwiftArkUIMVP', 'Handshake failed: %{public}s', this.mountError);
      return;
    }

    const err: string = nativeArkUI.mount(hostSchemaJson, (batchJson: string) => {
      this.applyIncomingBatch(batchJson);
    });
    if (err.length > 0) {
      this.mountError = err;
      hilog.error(0x0000, 'SwiftArkUIMVP', 'Mount error: %{public}s', err);
    }
  }

  aboutToDisappear(): void {
    nativeArkUI.unmount();
  }

  private applyIncomingBatch(batchJson: string): void {
    hilog.info(0x0000, 'SwiftArkUIMVP', 'applyIncomingBatch len=%{public}d head=%{public}s',
      batchJson.length, batchJson.slice(0, 180));
    const applied: boolean = this.store.applyBatchJson(batchJson);
    if (!applied && this.store.terminationError.length > 0) {
      this.mountError = this.store.terminationError;
      hilog.error(0x0000, 'SwiftArkUIMVP', 'Batch rejected: %{public}s', this.mountError);
    }
    this.revision += 1;
    hilog.info(0x0000, 'SwiftArkUIMVP', 'applyIncomingBatch applied=%{public}s rev=%{public}d',
      applied ? 'true' : 'false', this.revision);
  }

  private handleEvent(eventJson: string): void {
    hilog.info(0x0000, 'SwiftArkUIMVP', 'handleEvent %{public}s', eventJson);
    const status: number = nativeArkUI.dispatchEvent(eventJson);
    hilog.info(0x0000, 'SwiftArkUIMVP', 'handleEvent status=%{public}d', status);
    if (status < 0) {
      hilog.warn(0x0000, 'SwiftArkUIMVP', 'Event dispatch failed (status=%{public}d)', status);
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
          contentColor: '#FF182431',
          onEventJson: (eventJson: string) => {
            this.handleEvent(eventJson);
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#FFFFFFFF')
  }
}
