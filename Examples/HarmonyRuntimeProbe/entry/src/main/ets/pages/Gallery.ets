import { LengthMetrics, PathShape } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { common } from '@kit.AbilityKit';
import swiftProbe from 'libswiftprobe.so';

// A real XComponent canvas owned by the SwiftUI `nativeSurface` node. The
// native module (libswiftprobe.so) receives the OHNativeWindow and paints real
// RGBA pixels; `revision` is the SwiftUI -> native paint command channel.
@Component
struct CanvasSlice {
  @Prop token: number = 0;
  @Prop @Watch('onRevisionChanged') revision: number = 0;
  @State private ready: boolean = false;

  private doPaint(): void {
    swiftProbe.canvasPaint(this.revision);
  }

  onRevisionChanged(): void {
    this.doPaint();
  }

  // First paint after the XComponent surface is created.
  private onSurfaceReady(): void {
    this.ready = true;
    // The surface callback may land slightly after onLoad; defer one frame.
    setTimeout(() => { this.doPaint(); }, 0);
  }

  build() {
    Stack() {
      XComponent({
        id: 'swift-native-surface-' + String(this.token),
        type: XComponentType.SURFACE,
        libraryname: 'swiftprobe'
      })
        .width('100%')
        .height('100%')
        .onLoad(() => { this.onSurfaceReady(); })
        .hitTestBehavior(HitTestMode.None)
      Text('nativeSurface token=' + String(this.token) + ' rev=' + String(this.revision))
        .fontSize(18)
        .fontColor('#ffffffff')
        .shadow({ radius: 4, color: '#cc000000' })
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
    .borderRadius(12)
    .clip(true)
    .onAreaChange((_old: Area, newValue: Area) => {
      // Repaint after layout so the buffer matches the final frame size.
      if (this.ready) {
        setTimeout(() => { swiftProbe.canvasPaint(this.revision); }, 0);
      }
    })
    .accessibilityText('swift-native-surface-' + String(this.token))
    .id('swift-native-surface-' + String(this.token))
  }
}

interface AlertActionNode {
  title: string;
  role: string;
  enabled: boolean;
}

interface HistoryReply {
  ok: boolean;
  result?: HistoryResult;
}

interface HistoryResult {
  labels: string[];
  current: number;
}

interface FilterSpec {
  id: string;
  title: string;
  command: string;
  params: string;
}

// Mirrors FilterCatalog.ets / SmartFilterKind.library (31 filters). Kept in the
// probe adapter so SwiftUI stays data-driven and free of platform/engine APIs.
const FILTER_ITEMS: FilterSpec[] = [
  { id: 'gaussianBlur', title: '高斯模糊', command: 'filter.blur.gaussianBlur', params: '{"radius":4}' },
  { id: 'average', title: '平均', command: 'filter.blur.average', params: '{}' },
  { id: 'blur', title: '模糊', command: 'filter.blur.blur', params: '{}' },
  { id: 'blurMore', title: '进一步模糊', command: 'filter.blur.blurMore', params: '{}' },
  { id: 'boxBlur', title: '方框模糊', command: 'filter.blur.boxBlur', params: '{"radius":4}' },
  { id: 'motionBlur', title: '动感模糊', command: 'filter.blur.motionBlur', params: '{"angle":0,"distance":10}' },
  { id: 'radialBlur', title: '径向模糊', command: 'filter.blur.radialBlur', params: '{"amount":10,"method":"spin","quality":"good","centerX":0.5,"centerY":0.5}' },
  { id: 'surfaceBlur', title: '表面模糊', command: 'filter.blur.surfaceBlur', params: '{"radius":5,"threshold":15}' },
  { id: 'sharpen', title: '锐化', command: 'filter.sharpen.sharpen', params: '{}' },
  { id: 'sharpenMore', title: '进一步锐化', command: 'filter.sharpen.sharpenMore', params: '{}' },
  { id: 'sharpenEdges', title: '锐化边缘', command: 'filter.sharpen.sharpenEdges', params: '{}' },
  { id: 'unsharpMask', title: 'USM 锐化', command: 'filter.sharpen.unsharpMask', params: '{"amount":50,"radius":1,"threshold":0}' },
  { id: 'smartSharpen', title: '智能锐化', command: 'filter.sharpen.smartSharpen', params: '{"amount":100,"radius":1,"reduceNoise":10}' },
  { id: 'despeckle', title: '去斑点', command: 'filter.noise.despeckle', params: '{}' },
  { id: 'addNoise', title: '添加杂色', command: 'filter.noise.addNoise', params: '{"amount":12.5,"distribution":"uniform","monochromatic":false,"seed":0}' },
  { id: 'median', title: '中间值', command: 'filter.noise.median', params: '{"radius":2}' },
  { id: 'dustAndScratches', title: '蒙尘与划痕', command: 'filter.noise.dustAndScratches', params: '{"radius":2,"threshold":10}' },
  { id: 'mosaic', title: '马赛克', command: 'filter.pixelate.mosaic', params: '{"cellSize":12}' },
  { id: 'emboss', title: '浮雕', command: 'filter.stylize.emboss', params: '{"angle":135,"height":3,"amount":100}' },
  { id: 'findEdges', title: '查找边缘', command: 'filter.stylize.findEdges', params: '{}' },
  { id: 'solarize', title: '曝光过度', command: 'filter.stylize.solarize', params: '{}' },
  { id: 'twirl', title: '旋转扭曲', command: 'filter.distort.twirl', params: '{"angle":40}' },
  { id: 'pinch', title: '挤压', command: 'filter.distort.pinch', params: '{"amount":50}' },
  { id: 'spherize', title: '球面化', command: 'filter.distort.spherize', params: '{"amount":50,"mode":"normal"}' },
  { id: 'wave', title: '波浪', command: 'filter.distort.wave', params: '{"generators":3,"wavelengthMin":10,"wavelengthMax":80,"amplitudeMin":5,"amplitudeMax":20,"type":"sine","undefinedAreas":"wrap"}' },
  { id: 'ripple', title: '波纹', command: 'filter.distort.ripple', params: '{"amount":50,"size":"medium"}' },
  { id: 'polarCoordinates', title: '极坐标', command: 'filter.distort.polarCoordinates', params: '{"mode":"rectangularToPolar"}' },
  { id: 'highPass', title: '高反差保留', command: 'filter.other.highPass', params: '{"radius":10}' },
  { id: 'minimum', title: '最小值', command: 'filter.other.minimum', params: '{"radius":2,"preserve":"squareness"}' },
  { id: 'maximum', title: '最大值', command: 'filter.other.maximum', params: '{"radius":2,"preserve":"squareness"}' },
  { id: 'offset', title: '位移', command: 'filter.other.offset', params: '{"horizontal":4,"vertical":4,"undefinedAreas":"wrap"}' },
]

interface GalleryNode {
  id: number;
  kind: string;
  x: number;
  y: number;
  width: number;
  height: number;
  text: string;
  label: string;
  placeholder: string;
  image: string;
  fontSize: number;
  fontWeight: number;
  fontFamily: string;
  textAlignment: string;
  lineSpacing: number;
  tracking: number;
  underline: boolean;
  lineLimit: number;
  path: string;
  clipPath?: string;
  rotation: number;
  scaleX: number;
  scaleY: number;
  dash: number[];
  foreground?: number;
  background?: number;
  border?: number;
  borderWidth: number;
  radius: number;
  opacity: number;
  clip: boolean;
  scrollIndicators: boolean;
  scrollDirection: string;
  selected: boolean;
  enabled: boolean;
  hitTesting: boolean;
  gradientColors?: number[];
  boolValue?: boolean;
  doubleValue?: number;
  minValue?: number;
  maxValue?: number;
  stepValue?: number;
  intValue?: number;
  items?: string[];
  title?: string;
  subtitle?: string;
  styleName?: string;
  canGoBack?: boolean;
  tint?: number;
  alertActions?: AlertActionNode[];
  children: GalleryNode[];
}

@Observed
class GalleryModel {
  snapshot: GalleryNode;
  children: GalleryModel[];

  constructor(snapshot: GalleryNode) {
    this.snapshot = snapshot;
    this.children = snapshot.children.map((child: GalleryNode) => new GalleryModel(child));
  }

  update(snapshot: GalleryNode): void {
    const previous = new Map<number, GalleryModel>();
    this.children.forEach((child: GalleryModel) => previous.set(child.snapshot.id, child));
    this.snapshot = snapshot;
    const next = snapshot.children.map((child: GalleryNode) => {
      const retained = previous.get(child.id);
      if (!retained) return new GalleryModel(child);
      retained.update(child);
      return retained;
    });
    if (next.length !== this.children.length ||
      next.some((child: GalleryModel, index: number) => child !== this.children[index])) {
      this.children = next;
    }
  }
}

@Component
struct GalleryElement {
  @ObjectLink model: GalleryModel;
  @Prop parentX: number = 0;
  @Prop parentY: number = 0;
  @Prop parentOpacity: number = 1;
  @Consume('uiStyle') uiStyle: string;

  private scroller: Scroller = new Scroller();

  private isIOS(): boolean {
    return this.uiStyle === 'ios';
  }

  private color(value: number | undefined, fallback: string): string {
    return value === undefined ? fallback : '#' + value.toString(16).padStart(8, '0');
  }

  private action(event: number): void {
    if (this.model.snapshot.enabled && this.model.snapshot.hitTesting) {
      swiftProbe.galleryEvent(this.model.snapshot.id, event, '');
    }
  }

  private makeClipShape(path: string | undefined): PathShape | undefined {
    return path ? new PathShape({ commands: path }) : undefined;
  }

  private nativeSurfaceColor(revision: number): string {
    const palette: string[] = ['#ff1a73e8', '#ff34a853', '#fffbbc05', '#ffea4335'];
    return palette[Math.floor(revision) % palette.length];
  }

  private resolvedBackground(): string {
    const snap = this.model.snapshot;
    if (snap.kind === 'path' || snap.kind === 'navBar' || snap.kind === 'tabBar' || snap.kind === 'alert') {
      return '#00000000';
    }
    return this.color(snap.background, '#00000000');
  }

  private resolvedRadius(): number {
    const snap = this.model.snapshot;
    if (!this.isIOS() && snap.background === 0xffffffff && snap.radius >= 22) {
      return 16;
    }
    return snap.radius;
  }

  @Builder
  private children() {
    ForEach(this.model.children, (child: GalleryModel) => {
      GalleryElement({
        model: child,
        parentX: this.model.snapshot.x, parentY: this.model.snapshot.y, parentOpacity: this.model.snapshot.opacity
      })
    }, (child: GalleryModel) => String(child.snapshot.id))
  }

  @Builder
  private renderNavBar() {
    if (this.isIOS()) {
      // iOS 27 Liquid Glass navigation bar: floating circular < back button + centered title + style pill
      Stack() {
        if (this.model.snapshot.canGoBack) {
          Row() {
            Button({ type: ButtonType.Circle }) {
              Text('‹')
                .fontSize(24)
                .fontWeight(FontWeight.Medium)
                .fontColor('#ff000000')
                .offset({ y: -1 })
            }
            .width(40)
            .height(40)
            .backgroundColor('#e8ffffff')
            .border({ width: 0.8, color: '#ccffffff' })
            .shadow({ radius: 10, color: '#22000000', offsetY: 3 })
            .onClick(() => swiftProbe.galleryEvent(this.model.snapshot.id, 14, ''))
          }
          .width('100%')
          .justifyContent(FlexAlign.Start)
          .padding({ left: 16 })
        }

        Text(this.model.snapshot.title ?? '')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor('#ff000000')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 68, right: 86 })
          .hitTestBehavior(HitTestMode.None)

        Row() {
          Button('iOS 27', { type: ButtonType.Capsule })
            .height(32)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#ff007aff')
            .backgroundColor('#e8ffffff')
            .border({ width: 0.8, color: '#ccffffff' })
            .shadow({ radius: 8, color: '#20000000', offsetY: 2 })
            .onClick(() => {
              this.uiStyle = 'harmony';
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .padding({ right: 16 })
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .height('100%')
    } else {
      // HarmonyOS Native navigation header
      Row({ space: 10 }) {
        if (this.model.snapshot.canGoBack) {
          Button({ type: ButtonType.Circle }) {
            Text('←')
              .fontSize(18)
              .fontWeight(FontWeight.Medium)
              .fontColor('#ff182431')
          }
          .width(38)
          .height(38)
          .backgroundColor('#0d000000')
          .onClick(() => swiftProbe.galleryEvent(this.model.snapshot.id, 14, ''))
        }
        Text(this.model.snapshot.title ?? '')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor('#ff182431')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Button('HarmonyOS', { type: ButtonType.Capsule })
          .height(32)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#ff0a59f7')
          .backgroundColor('#180a59f7')
          .onClick(() => {
            this.uiStyle = 'ios';
          })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16 })
      .backgroundColor('#fff1f3f5')
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private renderSwitch() {
    if (this.isIOS()) {
      // iOS 27 elongated capsule switch (62x28 track, 36x24 pill thumb)
      Row() {
        Stack({ alignContent: (this.model.snapshot.boolValue ?? false) ? Alignment.End : Alignment.Start }) {
          Row()
            .width(36)
            .height(24)
            .borderRadius(12)
            .backgroundColor('#ffffffff')
            .shadow({ radius: 4, color: '#2e000000', offsetY: 1 })
        }
        .width(62)
        .height(28)
        .padding(2)
        .borderRadius(14)
        .backgroundColor((this.model.snapshot.boolValue ?? false)
          ? this.color(this.model.snapshot.tint, '#ff34c759')
          : '#33787880')
        .opacity(this.model.snapshot.enabled ? 1 : 0.45)
        .onClick(() => {
          if (this.model.snapshot.enabled) {
            const next = !(this.model.snapshot.boolValue ?? false);
            swiftProbe.galleryEvent(this.model.snapshot.id, 10, next ? '1' : '0');
          }
        })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    } else {
      // HarmonyOS Native ArkUI Switch
      Row() {
        Toggle({ type: ToggleType.Switch, isOn: this.model.snapshot.boolValue ?? false })
          .selectedColor(this.color(this.model.snapshot.tint, '#ff007dff'))
          .enabled(this.model.snapshot.enabled)
          .onChange((isOn: boolean) => {
            if (isOn !== (this.model.snapshot.boolValue ?? false)) {
              swiftProbe.galleryEvent(this.model.snapshot.id, 10, isOn ? '1' : '0');
            }
          })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private renderSlider() {
    if (this.isIOS()) {
      // iOS 27 6vp capsule track + elongated 36x22 white pill thumb
      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(6)
          .borderRadius(3)
          .backgroundColor('#22787880')
        Row()
          .width(`${Math.max(0, Math.min(100, (((this.model.snapshot.doubleValue ?? 0) - (this.model.snapshot.minValue ?? 0)) / Math.max(0.0001, (this.model.snapshot.maxValue ?? 1) - (this.model.snapshot.minValue ?? 0))) * 100))}%`)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.model.snapshot.enabled ? this.color(this.model.snapshot.tint, '#ff007aff') : '#738e8e93')
        Row()
          .width(36)
          .height(22)
          .borderRadius(11)
          .backgroundColor('#ffffffff')
          .border({ width: 0.6, color: '#14000000' })
          .shadow({ radius: 6, color: '#2b000000', offsetY: 2 })
          .position({
            x: Math.max(0, Math.min(
              Math.max(0, this.model.snapshot.width - 36),
              (((this.model.snapshot.doubleValue ?? 0) - (this.model.snapshot.minValue ?? 0)) / Math.max(0.0001, (this.model.snapshot.maxValue ?? 1) - (this.model.snapshot.minValue ?? 0))) * Math.max(0, this.model.snapshot.width - 36)
            )),
            y: Math.max(0, (this.model.snapshot.height - 22) / 2)
          })
      }
      .width('100%')
      .height('100%')
      .onTouch((event: TouchEvent) => {
        if (!this.model.snapshot.enabled || event.touches.length === 0) return;
        if (event.type === TouchType.Down || event.type === TouchType.Move || event.type === TouchType.Up) {
          const w = Math.max(1, this.model.snapshot.width);
          const frac = Math.max(0, Math.min(1, event.touches[0].x / w));
          const minV = this.model.snapshot.minValue ?? 0;
          const maxV = this.model.snapshot.maxValue ?? 1;
          const val = minV + frac * (maxV - minV);
          swiftProbe.galleryEvent(this.model.snapshot.id, 11, String(val));
        }
      })
    } else {
      // HarmonyOS Native ArkUI Slider
      Slider({
        value: this.model.snapshot.doubleValue ?? 0,
        min: this.model.snapshot.minValue ?? 0,
        max: this.model.snapshot.maxValue ?? 1,
        step: (this.model.snapshot.stepValue ?? 0) > 0 ? this.model.snapshot.stepValue : 0.01
      })
        .selectedColor(this.color(this.model.snapshot.tint, '#ff007dff'))
        .enabled(this.model.snapshot.enabled)
        .width('100%')
        .onChange((value: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.Moving || mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            swiftProbe.galleryEvent(this.model.snapshot.id, 11, String(value));
          }
        })
    }
  }

  @Builder
  private renderSegmented() {
    Row() {
      ForEach(this.model.snapshot.items ?? [], (item: string, idx: number) => {
        Text(item)
          .fontSize(13)
          .fontWeight(idx === (this.model.snapshot.intValue ?? 0) ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(idx === (this.model.snapshot.intValue ?? 0)
            ? (this.isIOS() ? '#ff000000' : '#ff0a59f7')
            : '#ff3c3c43')
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .layoutWeight(1)
          .height('100%')
          .borderRadius(999)
          .backgroundColor(idx === (this.model.snapshot.intValue ?? 0)
            ? (this.isIOS() ? '#ffffffff' : '#ffffffff')
            : '#00000000')
          .shadow(idx === (this.model.snapshot.intValue ?? 0) ? { radius: 4, color: '#1c000000', offsetY: 1 } : undefined)
          .onClick(() => {
            if (this.model.snapshot.enabled) {
              swiftProbe.galleryEvent(this.model.snapshot.id, 12, String(idx));
            }
          })
      }, (item: string, idx: number) => `${idx}_${item}`)
    }
    .width('100%')
    .height('100%')
    .padding(3)
    .borderRadius(999)
    .backgroundColor(this.isIOS() ? '#1f767680' : '#14000000')
  }

  @Builder
  private renderStepper() {
    if (this.isIOS()) {
      Row() {
        Row() {
          Text('−')
            .fontSize(20)
            .fontColor('#ff000000')
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height('100%')
            .onClick(() => {
              if (this.model.snapshot.enabled) swiftProbe.galleryEvent(this.model.snapshot.id, 13, '-1');
            })
          Divider().vertical(true).height(18).color('#24000000')
          Text('+')
            .fontSize(20)
            .fontColor('#ff000000')
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height('100%')
            .onClick(() => {
              if (this.model.snapshot.enabled) swiftProbe.galleryEvent(this.model.snapshot.id, 13, '1');
            })
        }
        .width(96)
        .height(34)
        .borderRadius(17)
        .backgroundColor('#1f767680')
        .opacity(this.model.snapshot.enabled ? 1 : 0.4)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center)
    } else {
      Row({ space: 6 }) {
        Button('−', { type: ButtonType.Capsule })
          .width(42)
          .height(32)
          .fontSize(16)
          .fontColor('#ff0a59f7')
          .backgroundColor('#180a59f7')
          .enabled(this.model.snapshot.enabled)
          .onClick(() => swiftProbe.galleryEvent(this.model.snapshot.id, 13, '-1'))
        Button('+', { type: ButtonType.Capsule })
          .width(42)
          .height(32)
          .fontSize(16)
          .fontColor('#ff0a59f7')
          .backgroundColor('#180a59f7')
          .enabled(this.model.snapshot.enabled)
          .onClick(() => swiftProbe.galleryEvent(this.model.snapshot.id, 13, '1'))
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private renderSemanticButton() {
    Button(this.model.snapshot.title ?? this.model.snapshot.text, { type: ButtonType.Capsule })
      .width('100%')
      .height('100%')
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.resolveButtonFg())
      .backgroundColor(this.resolveButtonBg())
      .enabled(this.model.snapshot.enabled)
      .opacity(this.model.snapshot.enabled ? 1 : 0.45)
      .onClick(() => this.action(1))
  }

  private resolveButtonBg(): string {
    const snap = this.model.snapshot;
    const isDestructive = snap.subtitle === 'destructive';
    const style = snap.styleName ?? 'bordered';
    const accent = isDestructive
      ? (this.isIOS() ? '#ffff3b30' : '#ffe84026')
      : this.color(snap.tint, this.isIOS() ? '#ff007aff' : '#ff0a59f7');
    if (style === 'borderedProminent' || style === 'filled') return accent;
    if (style === 'borderless' || style === 'link' || style === 'plain') return '#00000000';
    if (snap.tint !== undefined && !isDestructive) {
      return '#' + ((snap.tint & 0x00ffffff) | 0x26000000).toString(16).padStart(8, '0');
    }
    return this.isIOS() ? '#1f767680' : '#0f000000';
  }

  private resolveButtonFg(): string {
    const snap = this.model.snapshot;
    const isDestructive = snap.subtitle === 'destructive';
    const style = snap.styleName ?? 'bordered';
    if (style === 'borderedProminent' || style === 'filled') return '#ffffffff';
    if (isDestructive) return this.isIOS() ? '#ffff3b30' : '#ffe84026';
    return this.color(snap.tint, this.isIOS() ? '#ff007aff' : '#ff0a59f7');
  }

  @Builder
  private renderTabBar() {
    Row() {
      Row() {
        ForEach(this.model.snapshot.items ?? [], (label: string, idx: number) => {
          Column({ space: 2 }) {
            Text(label)
              .fontSize(13)
              .fontWeight(idx === (this.model.snapshot.intValue ?? 0) ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(idx === (this.model.snapshot.intValue ?? 0)
                ? (this.isIOS() ? '#ff007aff' : '#ff0a59f7')
                : '#ff6e6e73')
          }
          .layoutWeight(1)
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .borderRadius(999)
          .backgroundColor(idx === (this.model.snapshot.intValue ?? 0) && this.isIOS() ? '#18007aff' : '#00000000')
          .onClick(() => swiftProbe.galleryEvent(this.model.snapshot.id, 12, String(idx)))
        }, (label: string, idx: number) => `${idx}_${label}`)
      }
      .width('100%')
      .height(this.isIOS() ? 56 : '100%')
      .padding(this.isIOS() ? 4 : 0)
      .borderRadius(this.isIOS() ? 28 : 0)
      .backgroundColor(this.isIOS() ? '#ecffffff' : '#fff7f8fa')
      .border(this.isIOS() ? { width: 0.8, color: '#ccffffff' } : { width: { top: 0.5 }, color: '#1a000000' })
      .shadow(this.isIOS() ? { radius: 14, color: '#26000000', offsetY: 4 } : undefined)
    }
    .width('100%')
    .height('100%')
    .padding(this.isIOS() ? { left: 16, right: 16, top: 6, bottom: 6 } : 0)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderAlert() {
    Column({ space: 12 }) {
      if ((this.model.snapshot.title ?? '').length > 0) {
        Text(this.model.snapshot.title ?? '')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor('#ff000000')
          .width('100%')
      }
      if ((this.model.snapshot.subtitle ?? '').length > 0) {
        Text(this.model.snapshot.subtitle ?? '')
          .fontSize(14)
          .fontColor('#b83c3c43')
          .width('100%')
      }
      Row({ space: 10 }) {
        ForEach(this.model.snapshot.alertActions ?? [], (act: AlertActionNode, idx: number) => {
          Button(act.title, { type: ButtonType.Capsule })
            .layoutWeight(1)
            .height(42)
            .fontSize(15)
            .fontWeight(act.role === 'cancel' ? FontWeight.Medium : FontWeight.Bold)
            .fontColor(act.role === 'destructive'
              ? (this.isIOS() ? '#ffff3b30' : '#ffe84026')
              : (this.isIOS() ? '#ff000000' : '#ff0a59f7'))
            .backgroundColor(this.isIOS() ? '#14000000' : '#120a59f7')
            .enabled(act.enabled)
            .onClick(() => swiftProbe.galleryEvent(this.model.snapshot.id, 12, String(idx)))
        }, (act: AlertActionNode, idx: number) => `${idx}_${act.title}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding(20)
    .borderRadius(this.isIOS() ? 28 : 24)
    .backgroundColor(this.isIOS() ? '#f5f7f7fa' : '#ffffffff')
    .border({ width: 0.8, color: '#ccffffff' })
    .shadow({ radius: 28, color: '#38000000', offsetY: 10 })
  }

  @Builder
  private content() {
    if (this.model.snapshot.kind === 'navStack') {
      NavStackHost({ model: this.model })
    } else if (this.model.snapshot.kind === 'navBar') {
      this.renderNavBar()
    } else if (this.model.snapshot.kind === 'tabBar') {
      this.renderTabBar()
    } else if (this.model.snapshot.kind === 'alert') {
      this.renderAlert()
    } else if (this.model.snapshot.kind === 'switch') {
      this.renderSwitch()
    } else if (this.model.snapshot.kind === 'slider') {
      this.renderSlider()
    } else if (this.model.snapshot.kind === 'segmented') {
      this.renderSegmented()
    } else if (this.model.snapshot.kind === 'stepper') {
      this.renderStepper()
    } else if (this.model.snapshot.kind === 'semanticButton') {
      this.renderSemanticButton()
    } else if (this.model.snapshot.kind === 'divider') {
      Divider().color(this.isIOS() ? '#1e3c3c43' : '#14000000').strokeWidth(0.5)
    } else if (this.model.snapshot.kind === 'nativeSurface') {
      // The SwiftUI tree positions this node; revision (stepValue) is the paint
      // command. A real XComponent + native_drawing fills real pixels, proving
      // the SwiftUI -> ArkTS -> native canvas chain end to end.
      CanvasSlice({
        token: this.model.snapshot.intValue ?? 0,
        revision: this.model.snapshot.stepValue ?? 0
      })
    } else if (this.model.snapshot.kind === 'checkbox') {
      Toggle({ type: ToggleType.Checkbox, isOn: this.model.snapshot.boolValue ?? false })
        .selectedColor(this.color(this.model.snapshot.tint, this.isIOS() ? '#ff007aff' : '#ff007dff'))
        .enabled(this.model.snapshot.enabled)
        .onChange((isOn: boolean) => {
          if (isOn !== (this.model.snapshot.boolValue ?? false)) {
            swiftProbe.galleryEvent(this.model.snapshot.id, 10, isOn ? '1' : '0');
          }
        })
    } else if (this.model.snapshot.kind === 'menu') {
      Button((this.model.snapshot.title ?? '') + ' ⌄', { type: ButtonType.Capsule })
        .width('100%')
        .height('100%')
        .fontSize(14)
        .fontColor(this.isIOS() ? '#ff007aff' : '#ff0a59f7')
        .backgroundColor(this.isIOS() ? '#1f767680' : '#120a59f7')
        .bindMenu((this.model.snapshot.items ?? []).map((label: string, idx: number): MenuElement => ({
          value: idx === (this.model.snapshot.intValue ?? 0) ? '✓ ' + label : label,
          action: () => swiftProbe.galleryEvent(this.model.snapshot.id, 12, String(idx))
        })))
    } else if (this.model.snapshot.kind === 'progressLinear') {
      Progress({ value: (this.model.snapshot.doubleValue ?? 0) * 100, total: 100, type: ProgressType.Linear })
        .color(this.color(this.model.snapshot.tint, this.isIOS() ? '#ff007aff' : '#ff007dff'))
        .width('100%')
    } else if (this.model.snapshot.kind === 'progressCircular') {
      LoadingProgress()
        .color(this.color(this.model.snapshot.tint, this.isIOS() ? '#ff3c3c43' : '#ff007dff'))
        .width('100%')
        .height('100%')
    } else if (this.model.snapshot.kind === 'gradient' && this.model.snapshot.gradientColors && this.model.snapshot.gradientColors.length >= 2) {
      Row()
        .width('100%')
        .height('100%')
        .borderRadius(this.model.snapshot.radius)
        .linearGradient({
          angle: 135,
          colors: this.model.snapshot.gradientColors.map((c: number, i: number): [ResourceColor, number] => [
            this.color(c, '#ff007aff'),
            i / Math.max(1, (this.model.snapshot.gradientColors?.length ?? 2) - 1)
          ])
        })
        .hitTestBehavior(HitTestMode.None)
    } else if (this.model.snapshot.kind === 'text') {
      Text(this.model.snapshot.text)
        .fontSize(this.model.snapshot.fontSize + 'vp')
        .fontWeight(this.model.snapshot.fontWeight)
        .fontFamily(this.model.snapshot.fontFamily)
        .fontColor(this.color(this.model.snapshot.foreground, '#ff000000'))
        .textAlign(this.model.snapshot.textAlignment === 'center' ? TextAlign.Center :
          this.model.snapshot.textAlignment === 'end' ? TextAlign.End : TextAlign.Start)
        .lineSpacing(LengthMetrics.vp(this.model.snapshot.lineSpacing))
        .letterSpacing(this.model.snapshot.tracking + 'vp')
        .decoration({ type: this.model.snapshot.underline ? TextDecorationType.Underline : TextDecorationType.None })
        .maxLines(this.model.snapshot.lineLimit > 0 ? this.model.snapshot.lineLimit : 1000)
        .width('100%')
        .height('100%')
        .align(Alignment.TopStart)
        .hitTestBehavior(HitTestMode.None)
    } else if (this.model.snapshot.kind === 'image' && this.model.snapshot.image.length > 0) {
      Image('resource://RAWFILE/' + this.model.snapshot.image)
        .objectFit(ImageFit.Contain)
        .fillColor(this.color(this.model.snapshot.foreground, '#ff000000'))
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
    } else if (this.model.snapshot.kind === 'path') {
      Path().commands(this.model.snapshot.path)
        .width('100%')
        .height('100%')
        .fill(this.color(this.model.snapshot.background, '#00000000'))
        .stroke(this.color(this.model.snapshot.border, '#00000000'))
        .strokeWidth(this.model.snapshot.borderWidth)
        .strokeDashArray(this.model.snapshot.dash)
        .hitTestBehavior(HitTestMode.None)
    } else if (this.model.snapshot.kind === 'editor') {
      TextInput({ text: this.model.snapshot.text, placeholder: this.model.snapshot.placeholder })
        .backgroundColor(this.isIOS() ? '#14767680' : '#0d000000')
        .padding({ left: 12, right: 12 })
        .borderRadius(this.isIOS() ? 14 : 12)
        .fontSize(this.model.snapshot.fontSize)
        .fontColor(this.color(this.model.snapshot.foreground, '#ff000000'))
        .width('100%')
        .height('100%')
        .onSubmit(() => swiftProbe.galleryEvent(this.model.snapshot.id, 13, ''))
        .onFocus(() => this.action(8))
        .onBlur(() => this.action(9))
        .onChange((value: string) => {
          if (value !== this.model.snapshot.text) swiftProbe.galleryEvent(this.model.snapshot.id, 7, value);
        })
    } else if (this.model.snapshot.kind === 'scroll') {
      Scroll(this.scroller) {
        Stack({ alignContent: Alignment.TopStart }) {
          this.children()
        }
        .width(this.model.snapshot.children[0]?.width ?? this.model.snapshot.width)
        .height(this.model.snapshot.children[0]?.height ?? this.model.snapshot.height)
      }
      .width('100%')
      .height('100%')
      .scrollable(this.model.snapshot.scrollDirection === 'both' ? ScrollDirection.FREE :
        this.model.snapshot.scrollDirection === 'horizontal' ? ScrollDirection.Horizontal : ScrollDirection.Vertical)
      .scrollBar(this.model.snapshot.scrollIndicators ? BarState.Auto : BarState.Off)
    } else if (this.model.snapshot.kind === 'button' && this.model.snapshot.children.length === 0) {
      Text(this.model.snapshot.text)
        .fontSize(this.model.snapshot.fontSize + 'vp')
        .fontWeight(this.model.snapshot.fontWeight)
        .fontFamily(this.model.snapshot.fontFamily)
        .fontColor(this.color(this.model.snapshot.foreground, '#ff000000'))
        .width('100%')
        .height('100%')
        .align(Alignment.Center)
        .hitTestBehavior(HitTestMode.None)
    } else {
      this.children()
    }
  }

  @Builder
  private visual() {
    if (this.model.snapshot.kind === 'button' && this.model.snapshot.hitTesting) {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Stack({ alignContent: Alignment.TopStart }) {
          this.content()
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .height('100%')
      .padding(0)
      .borderRadius(0)
      .backgroundColor(Color.Transparent)
      .hoverEffect(HoverEffect.None)
      .accessibilityText(this.model.snapshot.label)
      .accessibilitySelected(this.model.snapshot.selected)
      .id(this.model.snapshot.label.length > 0 ? 'swift-action-' + this.model.snapshot.label : 'swift-node-' + String(this.model.snapshot.id))
      .onClick((event: ClickEvent) => {
        swiftProbe.galleryEvent(this.model.snapshot.id, 11,
          JSON.stringify([this.model.snapshot.x + event.x, this.model.snapshot.y + event.y]));
      })
      .parallelGesture(TapGesture({ count: 2 }).onAction((event: GestureEvent) => {
        const finger = event.fingerList[0];
        if (finger) swiftProbe.galleryEvent(this.model.snapshot.id, 12,
          JSON.stringify([this.model.snapshot.x + finger.localX, this.model.snapshot.y + finger.localY]));
      }))
      .onHover((hovered: boolean) => this.action(hovered ? 2 : 3))
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) this.action(4);
        if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.action(5);
      })
      .onFocus(() => this.action(8))
      .onBlur(() => this.action(9))
    } else if (this.model.snapshot.kind === 'dragArea') {
      // Pointer region: crop/marquee/move need drag phases, not a tap. Points go
      // up in root space ("phase|x|y") so the same DragGesture code sees the
      // same coordinates it would see on Android.
      Stack({ alignContent: Alignment.TopStart }) {
        this.content()
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
      .onTouch((event: TouchEvent) => {
        if (event.touches.length === 0) return;
        const touch = event.touches[0];
        const pointX = this.model.snapshot.x + touch.x;
        const pointY = this.model.snapshot.y + touch.y;
        const phase = event.type === TouchType.Down ? 2
          : (event.type === TouchType.Up || event.type === TouchType.Cancel) ? 3 : 1;
        hilog.info(0x0000, 'SwiftRuntimeProbe', 'dragArea id=%{public}d phase=%{public}d x=%{public}f y=%{public}f',
          this.model.snapshot.id, phase, pointX, pointY);
        swiftProbe.galleryEvent(this.model.snapshot.id, 19, `${phase}|${pointX}|${pointY}`);
      })
    } else {
      this.content()
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.visual()
    }
    .width(this.model.snapshot.width)
    .height(this.model.snapshot.height)
    .position({ x: this.model.snapshot.x - this.parentX, y: this.model.snapshot.y - this.parentY })
    .backgroundColor(this.resolvedBackground())
    .border({
      width: this.model.snapshot.kind === 'path' ? 0 : this.model.snapshot.borderWidth,
      radius: this.resolvedRadius(),
      color: this.color(this.model.snapshot.border, '#00000000')
    })
    .clip(this.model.snapshot.clip && !this.model.snapshot.clipPath)
    .clipShape(this.makeClipShape(this.model.snapshot.clipPath))
    .rotate({ angle: this.model.snapshot.rotation })
    .scale({ x: this.model.snapshot.scaleX, y: this.model.snapshot.scaleY })
    .opacity(this.parentOpacity > 0 ? Math.min(1, this.model.snapshot.opacity / this.parentOpacity) : 0)
    .enabled(this.model.snapshot.enabled)
    .hitTestBehavior(this.model.snapshot.hitTesting ? HitTestMode.Transparent : HitTestMode.None)
  }
}

@Component
struct NavStackHost {
  @ObjectLink @Watch('syncNavStack') model: GalleryModel;
  @Consume('uiStyle') uiStyle: string;
  @State private rootModel: GalleryModel | undefined = undefined;
  private pageInfos: NavPathStack = new NavPathStack();
  private pageCache: Map<string, GalleryModel> = new Map<string, GalleryModel>();

  aboutToAppear(): void {
    this.syncNavStack();
  }

  private syncNavStack(): void {
    const snap = this.model.snapshot;
    const pageKey = snap.subtitle ?? '0';
    const depth = snap.intValue ?? 0;
    const pageNode = snap.children.length > 0 ? snap.children[0] : undefined;
    if (!pageNode) return;

    const existing = this.pageCache.get(pageKey);
    if (existing) {
      existing.update(pageNode);
    } else {
      this.pageCache.set(pageKey, new GalleryModel(pageNode));
    }

    if (depth === 0 || pageKey === '0') {
      this.rootModel = this.pageCache.get('0') ?? this.pageCache.get(pageKey);
      const count = this.pageInfos.size();
      if (count === 1) {
        this.pageInfos.pop(true);
      } else if (count > 1) {
        this.pageInfos.clear(true);
      }
      return;
    }

    if (!this.rootModel) {
      this.rootModel = this.pageCache.get('0') ?? this.pageCache.get(pageKey);
    }

    const names = this.pageInfos.getAllPathName();
    const topName = names.length > 0 ? names[names.length - 1] : '';
    if (topName === pageKey && names.length === depth) {
      return;
    }
    if (depth > names.length) {
      this.pageInfos.pushPath({ name: pageKey }, true);
    } else if (depth < names.length) {
      while (this.pageInfos.size() > depth) {
        this.pageInfos.pop(true);
      }
    } else if (topName !== pageKey) {
      this.pageInfos.replacePath({ name: pageKey }, true);
    }
  }

  @Builder
  private buildDestination(name: string) {
    NavDestination() {
      if (this.pageCache.has(name)) {
        Stack({ alignContent: Alignment.TopStart }) {
          GalleryElement({
            model: this.pageCache.get(name) as GalleryModel,
            parentX: this.model.snapshot.x,
            parentY: this.model.snapshot.y,
            parentOpacity: this.model.snapshot.opacity
          })
        }
        .width('100%')
        .height('100%')
      }
    }
    .hideTitleBar(true)
    .backgroundColor(this.uiStyle === 'ios' ? '#fff2f2f7' : '#fff1f3f5')
    .onBackPressed(() => {
      if ((this.model.snapshot.intValue ?? 0) > 0) {
        swiftProbe.galleryEvent(this.model.snapshot.id, 14, '');
      }
      return false;
    })
  }

  build() {
    Navigation(this.pageInfos) {
      if (this.rootModel) {
        Stack({ alignContent: Alignment.TopStart }) {
          GalleryElement({
            model: this.rootModel,
            parentX: this.model.snapshot.x,
            parentY: this.model.snapshot.y,
            parentOpacity: this.model.snapshot.opacity
          })
        }
        .width('100%')
        .height('100%')
      }
    }
    .mode(NavigationMode.Stack)
    .hideTitleBar(true)
    .hideToolBar(true)
    .navDestination(this.buildDestination)
    .width('100%')
    .height('100%')
  }
}

@Entry
@Component
struct Gallery {
  @State private tree: GalleryModel | undefined = undefined;
  @State private importMessage: string = '';
  @Provide('uiStyle') uiStyle: string = 'ios';
  private mounted: boolean = false;
  private imageImported: boolean = false;
  private filterApplied: boolean = false;
  private layerSmart: boolean = false;
  private appliedFilterId: string = '';
  private filterStatus: string = '请选择图片';

  aboutToAppear(): void {
    // SwiftUI asks for a photo/file through a C ABI; ArkTS owns the picker.
    swiftProbe.setOpenPhotoHandler(() => { this.openPhotoFromHost(); });
    swiftProbe.setOpenFileHandler(() => { this.openFileFromHost(); });
    swiftProbe.setHistoryHandlers(
      () => { this.refreshHistoryFromEngine(); },
      (index: number) => { this.jumpHistoryFromEngine(index); });
    swiftProbe.setFilterHandlers(
      () => { this.pushFiltersToHost(); },
      (id: string) => { this.applyFilterFromHost(id); });
  }

  aboutToDisappear(): void {
    swiftProbe.setOpenPhotoHandler(null);
    swiftProbe.setOpenFileHandler(null);
    swiftProbe.setHistoryHandlers(null, null);
    swiftProbe.setFilterHandlers(null, null);
    if (this.mounted) swiftProbe.unmountGallery();
    this.mounted = false;
  }

  private openPhotoFromHost(): void {
    void this.pickAndImportPhoto();
  }

  private openFileFromHost(): void {
    void this.pickAndImportFile();
  }

  private async pickAndImportPhoto(): Promise<void> {
    try {
      const options = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 1;
      const selection = await new photoAccessHelper.PhotoViewPicker().select(options);
      const uri = selection.photoUris[0];
      if (uri) await this.importUri(uri);
    } catch (_) {
      this.importMessage = 'Picker failed';
    }
  }

  private async pickAndImportFile(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      const uris = await new picker.DocumentViewPicker(context).select(options);
      const uri = uris[0];
      if (uri) await this.importUri(uri);
    } catch (_) {
      this.importMessage = 'Picker failed';
    }
  }

  private async importUri(uri: string): Promise<void> {
    const file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
    try {
      const rc = swiftProbe.engineImportFd(file.fd);
      this.importMessage = rc === 0 ? 'Imported' : 'Import rc=' + String(rc);
      hilog.info(0x0000, 'SwiftRuntimeProbe', 'engineImportFd fd=%{public}d rc=%{public}d', file.fd, rc);
      if (rc === 0) {
        this.imageImported = true;
        this.filterApplied = false;
        this.layerSmart = false;
        this.appliedFilterId = '';
        this.filterStatus = '图片已导入，请选择滤镜';
        this.pushFiltersToHost();
        this.refreshHistoryFromEngine();
      }
    } finally {
      fileIo.closeSync(file);
    }
  }

  private refreshHistoryFromEngine(): void {
    try {
      const reply = JSON.parse(swiftProbe.engineHistory()) as HistoryReply;
      if (reply.ok && reply.result) {
        const labels = reply.result.labels;
        const current = reply.result.current;
        const lines = labels.map((label: string, index: number): string =>
          (index === current ? '✓ ' : '  ') + String(index + 1) + ' ' + label);
        swiftProbe.swiftUpdateHistory(lines.length > 0 ? lines.join('\n') : '历史为空');
      } else {
        swiftProbe.swiftUpdateHistory('历史不可用');
      }
    } catch (_) {
      swiftProbe.swiftUpdateHistory('历史读取失败');
    }
  }

  private jumpHistoryFromEngine(index: number): void {
    const params = '{"state":' + String(index) + '}';
    swiftProbe.engineExecute('history.selectState', params);
    swiftProbe.enginePresent();
    this.refreshHistoryFromEngine();
  }

  private pushFiltersToHost(): void {
    const lines: string[] = ['status|' + this.filterStatus];
    if (this.appliedFilterId.length > 0) lines.push('selected|' + this.appliedFilterId);
    for (const item of FILTER_ITEMS) {
      lines.push('filter|' + item.id + '|' + item.title);
    }
    swiftProbe.swiftUpdateFilters(lines.join('\n'));
  }

  private replyOk(reply: string): boolean {
    try {
      return (JSON.parse(reply) as HistoryReply).ok === true;
    } catch (_) {
      return false;
    }
  }

  private applyFilterFromHost(id: string): void {
    let spec: FilterSpec | undefined = undefined;
    for (const item of FILTER_ITEMS) {
      if (item.id === id) {
        spec = item;
        break;
      }
    }
    if (!spec) {
      this.filterStatus = '滤镜不存在';
      this.pushFiltersToHost();
      return;
    }
    if (!this.imageImported) {
      this.filterStatus = '请先打开图片';
      this.pushFiltersToHost();
      return;
    }
    // Same contract as DesktopToolPanel.chooseFilter: replace on filter change
    // or parameterless re-entry, otherwise update params in place. Deleting a
    // filter keeps the layer smart, so only convert once per imported image.
    const wasSmart = this.layerSmart;
    const replace = wasSmart && (this.appliedFilterId !== id || spec.params === '{}');
    if (replace) {
      const deleted = swiftProbe.engineExecute('layer.smartFilter.delete', '{"index":0}');
      if (!this.replyOk(deleted)) {
        this.filterStatus = '替换滤镜失败';
        this.pushFiltersToHost();
        return;
      }
      this.filterApplied = false;
    }
    if (!wasSmart) {
      const converted = swiftProbe.engineExecute('filter.convertForSmartFilters', '{}');
      if (!this.replyOk(converted)) {
        this.filterStatus = '转换智能对象失败';
        this.pushFiltersToHost();
        return;
      }
      this.layerSmart = true;
    }
    const useSetParams = wasSmart && !replace && this.appliedFilterId === id && spec.params !== '{}';
    const command = useSetParams ? 'layer.smartFilter.setParams' : spec.command;
    const payload = useSetParams
      ? '{"index":0,"params":' + spec.params + ',"coalesce":"crossswift-filter"}'
      : spec.params;
    const reply = swiftProbe.engineExecute(command, payload);
    if (!this.replyOk(reply)) {
      this.filterStatus = spec.title + ' 应用失败';
      this.pushFiltersToHost();
      return;
    }
    this.filterApplied = true;
    this.layerSmart = true;
    this.appliedFilterId = id;
    this.filterStatus = spec.title + ' · 可再编辑';
    swiftProbe.enginePresent();
    this.refreshHistoryFromEngine();
    this.pushFiltersToHost();
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.tree) {
        GalleryElement({ model: this.tree })
      }
      if (this.importMessage.length > 0) {
        Text(this.importMessage)
          .fontSize(12)
          .fontColor('#ffffffff')
          .backgroundColor('#cc1a73e8')
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .margin({ right: 8, top: 8 })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.uiStyle === 'ios' ? '#fff2f2f7' : '#fff1f3f5')
    .onAreaChange((_old: Area, area: Area) => {
      const width = Number(area.width);
      const height = Number(area.height);
      if (width <= 0 || height <= 0) return;
      if (this.mounted) {
        swiftProbe.resizeGallery(width, height);
      } else {
        this.mounted = true;
        swiftProbe.mountGallery((json: string) => {
          const snapshot = JSON.parse(json) as GalleryNode;
          if (this.tree && this.tree.snapshot.id === snapshot.id) {
            this.tree.update(snapshot);
          } else {
            this.tree = new GalleryModel(snapshot);
            hilog.info(0x0000, 'SwiftRuntimeProbe', 'SWIFT_GALLERY_PROBE mounted');
          }
        }, width, height, this.getUIContext().vp2px(1));
      }
    })
  }
}
