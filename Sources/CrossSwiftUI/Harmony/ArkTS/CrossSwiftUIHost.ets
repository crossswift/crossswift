import { displaySync } from '@kit.ArkGraphics2D';
import { LengthMetrics, PathShape } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { image } from '@kit.ImageKit';
import nativeApp from 'lib{{NATIVE_LIB_NAME}}.so';

// Empty unless the app opts in with HARMONY_SURFACE_LIBRARY. The named module
// must register an XComponent surface with the engine.
const NATIVE_SURFACE_LIBRARY: string = '{{NATIVE_SURFACE_LIB_NAME}}';

interface AlertActionNode {
  title: string;
  role: string;
  enabled: boolean;
}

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
  secure?: boolean;
  multiline?: boolean;
  plainTextField?: boolean;
  dark?: boolean;
  image: string;
  imageTemplate?: boolean;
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
  blurRadius?: number;
  backdropBlurRadius?: number;
  grayscale?: number;
  isDark?: boolean;
  shadowColor?: number;
  shadowRadius?: number;
  shadowX?: number;
  shadowY?: number;
  windowTransparent?: boolean;
  windowBleed?: number;
  windowCornerRadius?: number;
  clip: boolean;
  scrollIndicators: boolean;
  scrollDirection: string;
  scrollOffsetX?: number;
  scrollOffsetY?: number;
  selected: boolean;
  enabled: boolean;
  hitTesting: boolean;
  gradientKind?: string;
  gradientAngle?: number;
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

interface RawGalleryNode {
  id: number;
  kind: string;
  x?: number;
  y?: number;
  width?: number;
  height?: number;
  text?: string;
  label?: string;
  placeholder?: string;
  secure?: boolean;
  multiline?: boolean;
  plainTextField?: boolean;
  dark?: boolean;
  image?: string;
  imageTemplate?: boolean;
  fontSize?: number;
  fontWeight?: number;
  fontFamily?: string;
  textAlignment?: string;
  lineSpacing?: number;
  tracking?: number;
  underline?: boolean;
  lineLimit?: number;
  path?: string;
  clipPath?: string;
  rotation?: number;
  scaleX?: number;
  scaleY?: number;
  dash?: number[];
  foreground?: number;
  background?: number;
  border?: number;
  borderWidth?: number;
  radius?: number;
  opacity?: number;
  blurRadius?: number;
  backdropBlurRadius?: number;
  grayscale?: number;
  isDark?: boolean;
  shadowColor?: number;
  shadowRadius?: number;
  shadowX?: number;
  shadowY?: number;
  windowTransparent?: boolean;
  windowBleed?: number;
  windowCornerRadius?: number;
  clip?: boolean;
  scrollIndicators?: boolean;
  scrollDirection?: string;
  scrollOffsetX?: number;
  scrollOffsetY?: number;
  selected?: boolean;
  enabled?: boolean;
  hitTesting?: boolean;
  gradientKind?: string;
  gradientAngle?: number;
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
  children?: RawGalleryNode[];
}

interface ChildOrderPatch {
  id: number;
  children: number[];
}

interface HarmonyFrameEnvelope {
  mode?: string;
  sessionGeneration?: number;
  rootId?: number;
  isDark?: boolean;
  windowTransparent?: boolean;
  windowBleed?: number;
  windowCornerRadius?: number;
  contentWidth?: number;
  contentHeight?: number;
  hasActiveAnimations?: boolean;
  upserts?: RawGalleryNode[];
  childOrders?: ChildOrderPatch[];
  removes?: number[];
}

function hydrateGalleryNode(raw: RawGalleryNode): GalleryNode {
  const rawChildren = raw.children ?? [];
  return {
    id: raw.id,
    kind: raw.kind,
    x: raw.x ?? 0,
    y: raw.y ?? 0,
    width: raw.width ?? 0,
    height: raw.height ?? 0,
    text: raw.text ?? '',
    label: raw.label ?? '',
    placeholder: raw.placeholder ?? '',
    secure: raw.secure ?? false,
    multiline: raw.multiline ?? false,
    plainTextField: raw.plainTextField,
    dark: raw.dark,
    image: raw.image ?? '',
    imageTemplate: raw.imageTemplate,
    fontSize: raw.fontSize ?? 14,
    fontWeight: raw.fontWeight ?? 400,
    fontFamily: raw.fontFamily ?? '',
    textAlignment: raw.textAlignment ?? 'start',
    lineSpacing: raw.lineSpacing ?? 0,
    tracking: raw.tracking ?? 0,
    underline: raw.underline ?? false,
    lineLimit: raw.lineLimit ?? 0,
    path: raw.path ?? '',
    clipPath: raw.clipPath,
    rotation: raw.rotation ?? 0,
    scaleX: raw.scaleX ?? 1,
    scaleY: raw.scaleY ?? 1,
    dash: raw.dash ?? [],
    foreground: raw.foreground,
    background: raw.background,
    border: raw.border,
    borderWidth: raw.borderWidth ?? 0,
    radius: raw.radius ?? 0,
    opacity: raw.opacity ?? 1,
    blurRadius: raw.blurRadius ?? 0,
    backdropBlurRadius: raw.backdropBlurRadius,
    grayscale: raw.grayscale,
    isDark: raw.isDark,
    shadowColor: raw.shadowColor,
    shadowRadius: raw.shadowRadius,
    shadowX: raw.shadowX,
    shadowY: raw.shadowY,
    windowTransparent: raw.windowTransparent,
    windowBleed: raw.windowBleed,
    windowCornerRadius: raw.windowCornerRadius,
    clip: raw.clip ?? false,
    scrollIndicators: raw.scrollIndicators ?? true,
    scrollDirection: raw.scrollDirection ?? 'vertical',
    scrollOffsetX: raw.scrollOffsetX ?? 0,
    scrollOffsetY: raw.scrollOffsetY ?? 0,
    selected: raw.selected ?? false,
    enabled: raw.enabled ?? true,
    hitTesting: raw.hitTesting ?? true,
    gradientKind: raw.gradientKind,
    gradientAngle: raw.gradientAngle,
    gradientColors: raw.gradientColors,
    boolValue: raw.boolValue ?? false,
    doubleValue: raw.doubleValue ?? 0,
    minValue: raw.minValue ?? 0,
    maxValue: raw.maxValue ?? 1,
    stepValue: raw.stepValue ?? 0,
    intValue: raw.intValue ?? 0,
    items: raw.items,
    title: raw.title,
    subtitle: raw.subtitle,
    styleName: raw.styleName,
    canGoBack: raw.canGoBack ?? false,
    tint: raw.tint,
    alertActions: raw.alertActions,
    children: rawChildren.map((child: RawGalleryNode) => hydrateGalleryNode(child))
  };
}

@Observed
class GalleryModel {
  snapshot: GalleryNode;
  children: GalleryModel[];

  constructor(snapshot: GalleryNode, children?: GalleryModel[]) {
    this.snapshot = snapshot;
    if (children !== undefined) {
      this.children = children;
    } else {
      this.children = snapshot.children.map((child: GalleryNode) => new GalleryModel(child));
    }
  }

  setChildrenIfChanged(next: GalleryModel[]): void {
    if (next.length !== this.children.length ||
      next.some((child: GalleryModel, index: number) => child !== this.children[index])) {
      this.children = next;
    }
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
    this.setChildrenIfChanged(next);
  }
}

/// Renders an in-memory image frame (`mem://frame/…`) by decoding its bytes
/// with ImageKit. The Swift runtime owns the bytes; this component asks the
/// native host for them and keeps the previous PixelMap until the new decode
/// finishes, so a slow decode drops stale frames instead of flickering.
@Component
struct MemoryFrameImage {
  @Prop @Watch('onPathChanged') path: string = '';
  @State private frame: image.PixelMap | undefined = undefined;
  @State private targetWidth: number = 0;
  @State private targetHeight: number = 0;
  private loadToken: number = 0;

  aboutToAppear(): void {
    this.reload();
  }

  aboutToDisappear(): void {
    this.loadToken++;
    if (this.frame !== undefined) {
      this.frame.release().catch(() => {});
      this.frame = undefined;
    }
  }

  private onPathChanged(): void {
    this.reload();
  }

  private handleAreaChange(_old: Area, area: Area): void {
    const scale = this.getUIContext().vp2px(1);
    const width = Math.max(1, Math.round(Number(area.width) * scale));
    const height = Math.max(1, Math.round(Number(area.height) * scale));
    if (width === this.targetWidth && height === this.targetHeight) return;
    this.targetWidth = width;
    this.targetHeight = height;
    this.reload();
  }

  private async reload(): Promise<void> {
    const token = ++this.loadToken;
    if (this.path.length === 0) return;
    // The N-API worker resolves this off the UI thread and hands ArkTS an
    // external ArrayBuffer backed by the retained Swift frame; no byte copy
    // happens on the UI thread.
    const bytes = await nativeApp.imageBytesAsync(this.path);
    if (token !== this.loadToken || !bytes || bytes.byteLength === 0) return;
    const source = image.createImageSource(bytes);
    if (!source) return;
    try {
      const info = await source.getImageInfo();
      if (token !== this.loadToken) return;
      const targetWidth = this.targetWidth > 0 ? this.targetWidth : 512;
      const targetHeight = this.targetHeight > 0 ? this.targetHeight : 512;
      const scale = Math.min(targetWidth / Math.max(1, info.size.width),
        targetHeight / Math.max(1, info.size.height), 1);
      const options: image.DecodingOptions = {
        desiredSize: {
          width: Math.max(1, Math.round(info.size.width * scale)),
          height: Math.max(1, Math.round(info.size.height * scale)),
        },
      };
      const pixelMap = await source.createPixelMap(options);
      if (token !== this.loadToken) {
        pixelMap.release().catch(() => {});
        return;
      }
      const previous = this.frame;
      this.frame = pixelMap;
      if (previous !== undefined) previous.release().catch(() => {});
    } finally {
      source.release().catch(() => {});
    }
  }

  build() {
    Column() {
      if (this.frame !== undefined) {
        Image(this.frame)
          .objectFit(ImageFit.Contain)
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
      } else {
        Row()
          .width('100%')
          .height('100%')
          .backgroundColor('#000000')
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((_old: Area, area: Area) => { this.handleAreaChange(_old, area); })
  }
}

class GalleryEffectModifier implements AttributeModifier<StackAttribute> {
  private snap: GalleryNode;
  private resetClipShape: boolean;
  private resetShadow: boolean;
  private resetRotate: boolean;
  private resetScale: boolean;
  private resetBlur: boolean;
  private resetGrayscale: boolean;

  constructor(
    snap: GalleryNode,
    resetClipShape: boolean,
    resetShadow: boolean,
    resetRotate: boolean,
    resetScale: boolean,
    resetBlur: boolean,
    resetGrayscale: boolean
  ) {
    this.snap = snap;
    this.resetClipShape = resetClipShape;
    this.resetShadow = resetShadow;
    this.resetRotate = resetRotate;
    this.resetScale = resetScale;
    this.resetBlur = resetBlur;
    this.resetGrayscale = resetGrayscale;
  }

  applyNormalAttribute(instance: StackAttribute): void {
    const snap = this.snap;
    if (snap.clipPath) {
      instance.clipShape(new PathShape({ commands: snap.clipPath }));
    } else if (this.resetClipShape) {
      instance.clipShape(undefined);
    }

    if (snap.shadowRadius && snap.shadowRadius > 0) {
      const shadowColor = snap.shadowColor === undefined
        ? '#28000000'
        : '#' + snap.shadowColor.toString(16).padStart(8, '0');
      instance.shadow({
        radius: snap.shadowRadius,
        color: shadowColor,
        offsetX: snap.shadowX ?? 0,
        offsetY: snap.shadowY ?? 0,
        fill: false
      });
    } else if (this.resetShadow) {
      instance.shadow({ radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 });
    }

    if (snap.rotation !== 0) {
      instance.rotate({ angle: snap.rotation });
    } else if (this.resetRotate) {
      instance.rotate({ angle: 0 });
    }

    if (snap.scaleX !== 1 || snap.scaleY !== 1) {
      instance.scale({ x: snap.scaleX, y: snap.scaleY });
    } else if (this.resetScale) {
      instance.scale({ x: 1, y: 1 });
    }

    const blur = snap.blurRadius ?? 0;
    if (blur > 0) {
      instance.blur(blur);
    } else if (this.resetBlur) {
      instance.blur(0);
    }

    const gray = snap.grayscale ?? 0;
    if (gray > 0) {
      instance.grayscale(gray);
    } else if (this.resetGrayscale) {
      instance.grayscale(0);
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
  @Consume('isDesktop') isDesktop: boolean;
  @Consume('surfaceId') surfaceId: number;
  @Consume('effectiveDark') isDark: boolean;

  private scroller: Scroller = new Scroller();
  private hadClipShape: boolean = false;
  private hadShadow: boolean = false;
  private hadRotate: boolean = false;
  private hadScale: boolean = false;
  private hadBlur: boolean = false;
  private hadGrayscale: boolean = false;

  private resolveEffectModifier(): GalleryEffectModifier | undefined {
    const snap = this.model.snapshot;
    const hasClipShape = Boolean(snap.clipPath);
    const hasShadow = Boolean(snap.shadowRadius && snap.shadowRadius > 0);
    const hasRotate = snap.rotation !== 0;
    const hasScale = snap.scaleX !== 1 || snap.scaleY !== 1;
    const hasBlur = (snap.blurRadius ?? 0) > 0;
    const hasGrayscale = (snap.grayscale ?? 0) > 0;

    const resetClipShape = !hasClipShape && this.hadClipShape;
    const resetShadow = !hasShadow && this.hadShadow;
    const resetRotate = !hasRotate && this.hadRotate;
    const resetScale = !hasScale && this.hadScale;
    const resetBlur = !hasBlur && this.hadBlur;
    const resetGrayscale = !hasGrayscale && this.hadGrayscale;

    this.hadClipShape = hasClipShape;
    this.hadShadow = hasShadow;
    this.hadRotate = hasRotate;
    this.hadScale = hasScale;
    this.hadBlur = hasBlur;
    this.hadGrayscale = hasGrayscale;

    if (!hasClipShape && !hasShadow && !hasRotate && !hasScale && !hasBlur && !hasGrayscale &&
      !resetClipShape && !resetShadow && !resetRotate && !resetScale && !resetBlur && !resetGrayscale) {
      return undefined;
    }
    return new GalleryEffectModifier(
      snap,
      resetClipShape,
      resetShadow,
      resetRotate,
      resetScale,
      resetBlur,
      resetGrayscale
    );
  }

  private isIOS(): boolean {
    return this.uiStyle === 'ios';
  }

  private imageSource(path: string): string {
    if (path.startsWith('/')) return 'file://' + path;
    if (path.includes('://')) return path;
    return 'resource://RAWFILE/' + path;
  }

  private resolvedTextAlignment(): Alignment {
    const snap = this.model.snapshot;
    const singleLine = snap.lineLimit === 1 || (!snap.text.includes('\n') && snap.height <= snap.fontSize * 2.2);
    if (singleLine) {
      if (snap.textAlignment === 'center') return Alignment.Center;
      if (snap.textAlignment === 'end') return Alignment.End;
      return Alignment.Start;
    }
    if (snap.textAlignment === 'center') return Alignment.Top;
    if (snap.textAlignment === 'end') return Alignment.TopEnd;
    return Alignment.TopStart;
  }

  private color(value: number | undefined, fallback: string): string {
    return value === undefined ? fallback : '#' + value.toString(16).padStart(8, '0');
  }

  private emitEvent(id: number, event: number, text: string): void {
    if (this.surfaceId === 0) {
      nativeApp.appEvent(id, event, text);
    } else {
      nativeApp.surfaceEvent(this.surfaceId, id, event, text);
    }
  }

  private action(event: number): void {
    if (this.model.snapshot.enabled && this.model.snapshot.hitTesting) {
      this.emitEvent(this.model.snapshot.id, event, '');
    }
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
    if (!this.isDesktop && !this.isIOS() && snap.background === 0xffffffff && snap.radius >= 22) {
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
            .onClick(() => this.emitEvent(this.model.snapshot.id, 14, ''))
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
          .onClick(() => this.emitEvent(this.model.snapshot.id, 14, ''))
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
            this.emitEvent(this.model.snapshot.id, 10, next ? '1' : '0');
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
              this.emitEvent(this.model.snapshot.id, 10, isOn ? '1' : '0');
            }
          })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
  }

  private isNodeDark(): boolean {
    return this.model.snapshot.dark ?? this.isDark;
  }

  private resolveButtonHorizontalPadding(): number {
    const style = this.model.snapshot.styleName ?? 'bordered';
    if (style === 'borderless' || style === 'link' || style === 'plain') return 0;
    return 6;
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
          .backgroundColor(this.isNodeDark() ? '#40ffffff' : '#22787880')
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
          // 11 is a move (gesture still open); 20 ends it, so one drag is one
          // undo step instead of one per sample.
          this.emitEvent(this.model.snapshot.id, event.type === TouchType.Up ? 20 : 11, String(val));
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
        .trackColor(this.isNodeDark() ? '#47ffffff' : '#1f000000')
        .enabled(this.model.snapshot.enabled)
        .width('100%')
        .onChange((value: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.Moving) {
            this.emitEvent(this.model.snapshot.id, 11, String(value));
          } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.emitEvent(this.model.snapshot.id, 20, String(value));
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
              this.emitEvent(this.model.snapshot.id, 12, String(idx));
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
              if (this.model.snapshot.enabled) this.emitEvent(this.model.snapshot.id, 13, '-1');
            })
          Divider().vertical(true).height(18).color('#24000000')
          Text('+')
            .fontSize(20)
            .fontColor('#ff000000')
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height('100%')
            .onClick(() => {
              if (this.model.snapshot.enabled) this.emitEvent(this.model.snapshot.id, 13, '1');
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
          .onClick(() => this.emitEvent(this.model.snapshot.id, 13, '-1'))
        Button('+', { type: ButtonType.Capsule })
          .width(42)
          .height(32)
          .fontSize(16)
          .fontColor('#ff0a59f7')
          .backgroundColor('#180a59f7')
          .enabled(this.model.snapshot.enabled)
          .onClick(() => this.emitEvent(this.model.snapshot.id, 13, '1'))
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private renderSemanticButton() {
    Button({ type: ButtonType.Capsule }) {
      Text(this.model.snapshot.title ?? this.model.snapshot.text)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.resolveButtonFg())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .padding({
          left: this.resolveButtonHorizontalPadding(),
          right: this.resolveButtonHorizontalPadding(),
        })
    }
      .width('100%')
      .height('100%')
      .padding(0)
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
          .onClick(() => this.emitEvent(this.model.snapshot.id, 12, String(idx)))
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
            .onClick(() => this.emitEvent(this.model.snapshot.id, 12, String(idx)))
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
  private renderNativeSurface() {
    if (NATIVE_SURFACE_LIBRARY.length > 0) {
      XComponent({
        id: 'swift-native-surface-' + String(this.surfaceId) + '-' + String(this.model.snapshot.id),
        type: XComponentType.SURFACE,
        libraryname: NATIVE_SURFACE_LIBRARY
      })
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
    } else {
      XComponent({
        id: 'swift-native-surface-' + String(this.surfaceId) + '-' + String(this.model.snapshot.id),
        type: XComponentType.SURFACE
      })
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
    }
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
    } else if (this.model.snapshot.kind === 'nativeSurface') {
      this.renderNativeSurface()
    } else if (this.model.snapshot.kind === 'divider') {
      Divider().color(this.isIOS() ? '#1e3c3c43' : '#14000000').strokeWidth(0.5)
    } else if (this.model.snapshot.kind === 'checkbox') {
      Toggle({ type: ToggleType.Checkbox, isOn: this.model.snapshot.boolValue ?? false })
        .selectedColor(this.color(this.model.snapshot.tint, this.isIOS() ? '#ff007aff' : '#ff007dff'))
        .enabled(this.model.snapshot.enabled)
        .onChange((isOn: boolean) => {
          if (isOn !== (this.model.snapshot.boolValue ?? false)) {
            this.emitEvent(this.model.snapshot.id, 10, isOn ? '1' : '0');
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
          action: () => this.emitEvent(this.model.snapshot.id, 12, String(idx))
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
      if (this.model.snapshot.gradientKind === 'radial') {
        Row()
          .width('100%')
          .height('100%')
          .borderRadius(this.model.snapshot.radius)
          .radialGradient({
            center: ['50%', '50%'],
            radius: Math.max(this.model.snapshot.width, this.model.snapshot.height) * 0.5,
            colors: this.model.snapshot.gradientColors.map((c: number, i: number): [ResourceColor, number] => [
              this.color(c, '#ff007aff'),
              i / Math.max(1, (this.model.snapshot.gradientColors?.length ?? 2) - 1)
            ])
          })
          .hitTestBehavior(HitTestMode.None)
      } else if (this.model.snapshot.gradientKind === 'angular') {
        Row()
          .width('100%')
          .height('100%')
          .borderRadius(this.model.snapshot.radius)
          .sweepGradient({
            center: ['50%', '50%'],
            start: 0,
            end: 360,
            colors: this.model.snapshot.gradientColors.map((c: number, i: number): [ResourceColor, number] => [
              this.color(c, '#ff007aff'),
              i / Math.max(1, (this.model.snapshot.gradientColors?.length ?? 2) - 1)
            ])
          })
          .hitTestBehavior(HitTestMode.None)
      } else {
        Row()
          .width('100%')
          .height('100%')
          .borderRadius(this.model.snapshot.radius)
          .linearGradient({
            angle: this.model.snapshot.gradientAngle ?? 135,
            colors: this.model.snapshot.gradientColors.map((c: number, i: number): [ResourceColor, number] => [
              this.color(c, '#ff007aff'),
              i / Math.max(1, (this.model.snapshot.gradientColors?.length ?? 2) - 1)
            ])
          })
          .hitTestBehavior(HitTestMode.None)
      }
    } else if (this.model.snapshot.kind === 'text') {
      Text(this.model.snapshot.text)
        .fontSize(this.model.snapshot.fontSize + 'vp')
        .fontWeight(this.model.snapshot.fontWeight)
        .fontFamily(this.model.snapshot.fontFamily)
        .fontColor(this.color(this.model.snapshot.foreground, this.isDark ? '#ffffffff' : '#ff000000'))
        .textAlign(this.model.snapshot.textAlignment === 'center' ? TextAlign.Center :
          this.model.snapshot.textAlignment === 'end' ? TextAlign.End : TextAlign.Start)
        .lineSpacing(LengthMetrics.vp(this.model.snapshot.lineSpacing))
        .letterSpacing(this.model.snapshot.tracking + 'vp')
        .decoration({ type: this.model.snapshot.underline ? TextDecorationType.Underline : TextDecorationType.None })
        .maxLines(this.model.snapshot.lineLimit > 0 ? this.model.snapshot.lineLimit : 1000)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .height('100%')
        .align(this.resolvedTextAlignment())
        .hitTestBehavior(HitTestMode.None)
    } else if (this.model.snapshot.kind === 'image' && this.model.snapshot.image.length > 0) {
      if (this.model.snapshot.image.startsWith('mem://')) {
        Row() {
          MemoryFrameImage({ path: this.model.snapshot.image })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      } else if (this.model.snapshot.imageTemplate) {
        Image(this.imageSource(this.model.snapshot.image))
          .objectFit(ImageFit.Contain)
          .fillColor(this.color(this.model.snapshot.foreground, this.isDark ? '#ffffffff' : '#ff000000'))
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
      } else {
        Image(this.imageSource(this.model.snapshot.image))
          .objectFit(ImageFit.Contain)
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.None)
      }
    } else if (this.model.snapshot.kind === 'path') {
      Path().commands(this.model.snapshot.path)
        .width('100%')
        .height('100%')
        .fill(this.color(this.model.snapshot.background, '#00000000'))
        .stroke(this.color(this.model.snapshot.border, '#00000000'))
        .strokeWidth(this.model.snapshot.borderWidth)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
        .strokeDashArray(this.model.snapshot.dash)
        .hitTestBehavior(HitTestMode.None)
    } else if (this.model.snapshot.kind === 'editor') {
      if (this.model.snapshot.multiline) {
        TextArea({ text: this.model.snapshot.text, placeholder: this.model.snapshot.placeholder })
          .backgroundColor(this.model.snapshot.plainTextField ? Color.Transparent
            : (this.isDesktop ? (this.isNodeDark() ? '#14ffffff' : '#ffffffff') : (this.isNodeDark() ? '#14ffffff' : (this.isIOS() ? '#14767680' : '#0d000000'))))
          .padding(this.model.snapshot.plainTextField ? 0
            : (this.isDesktop ? { left: 8, right: 8, top: 6, bottom: 6 } : { left: 12, right: 12, top: 8, bottom: 8 }))
          .borderRadius(this.model.snapshot.plainTextField ? 0 : (this.isDesktop ? 6 : (this.isIOS() ? 14 : 12)))
          .border(this.isDesktop && !this.model.snapshot.plainTextField
            ? { width: 1, color: this.isNodeDark() ? '#26ffffff' : '#24000000', radius: 6 }
            : { width: 0, color: '#00000000' })
          .fontSize(this.model.snapshot.fontSize + 'vp')
          .fontWeight(this.model.snapshot.fontWeight)
          .fontColor(this.color(this.model.snapshot.foreground, this.isNodeDark() ? '#ffffffff' : '#ff000000'))
          .placeholderFont({ size: this.model.snapshot.fontSize + 'vp', weight: this.model.snapshot.fontWeight })
          .placeholderColor(this.isNodeDark() ? '#ff9a9aa0' : '#ff6c6c72')
          .caretColor(this.isNodeDark() ? '#ff409cff' : '#ff007aff')
          .hoverEffect(this.model.snapshot.plainTextField ? HoverEffect.None : HoverEffect.Auto)
          .width('100%')
          .height('100%')
          .onFocus(() => this.action(8))
          .onBlur(() => this.action(9))
          .onChange((value: string) => {
            if (value !== this.model.snapshot.text) this.emitEvent(this.model.snapshot.id, 7, value);
          })
      } else {
        TextInput({ text: this.model.snapshot.text, placeholder: this.model.snapshot.placeholder })
          .type(this.model.snapshot.secure ? InputType.Password : InputType.Normal)
          .backgroundColor(this.model.snapshot.plainTextField ? Color.Transparent
            : (this.isDesktop ? (this.isNodeDark() ? '#14ffffff' : '#ffffffff') : (this.isNodeDark() ? '#14ffffff' : (this.isIOS() ? '#14767680' : '#0d000000'))))
          .padding(this.model.snapshot.plainTextField ? 0
            : (this.isDesktop ? { left: 8, right: 8, top: 0, bottom: 0 } : { left: 12, right: 12, top: 0, bottom: 0 }))
          .borderRadius(this.model.snapshot.plainTextField ? 0 : (this.isDesktop ? 6 : (this.isIOS() ? 14 : 12)))
          .border(this.isDesktop && !this.model.snapshot.plainTextField
            ? { width: 1, color: this.isNodeDark() ? '#26ffffff' : '#24000000', radius: 6 }
            : { width: 0, color: '#00000000' })
          .fontSize(this.model.snapshot.fontSize + 'vp')
          .fontWeight(this.model.snapshot.fontWeight)
          .fontColor(this.color(this.model.snapshot.foreground, this.isNodeDark() ? '#ffffffff' : '#ff000000'))
          .placeholderFont({ size: this.model.snapshot.fontSize + 'vp', weight: this.model.snapshot.fontWeight })
          .placeholderColor(this.isNodeDark() ? '#ff9a9aa0' : '#ff6c6c72')
          .caretColor(this.isNodeDark() ? '#ff409cff' : '#ff007aff')
          .hoverEffect(this.model.snapshot.plainTextField ? HoverEffect.None : HoverEffect.Auto)
          .width('100%')
          .height('100%')
          .onSubmit(() => this.emitEvent(this.model.snapshot.id, 16, ''))
          .onFocus(() => this.action(8))
          .onBlur(() => this.action(9))
          .onChange((value: string) => {
            if (value !== this.model.snapshot.text) this.emitEvent(this.model.snapshot.id, 7, value);
          })
      }
    } else if (this.model.snapshot.kind === 'scroll') {
      Scroll(this.scroller) {
        Stack({ alignContent: Alignment.TopStart }) {
          this.children()
        }
        .width(this.model.children.length > 0 ? this.model.children[0].snapshot.width : this.model.snapshot.width)
        .height(this.model.children.length > 0 ? this.model.children[0].snapshot.height : this.model.snapshot.height)
      }
      .align(Alignment.TopStart)
      .width('100%')
      .height('100%')
      .scrollable(this.model.snapshot.scrollDirection === 'both' ? ScrollDirection.FREE :
        this.model.snapshot.scrollDirection === 'horizontal' ? ScrollDirection.Horizontal : ScrollDirection.Vertical)
      .scrollBar(this.model.snapshot.scrollIndicators ? BarState.Auto : BarState.Off)
    } else if (this.model.snapshot.kind === 'button' && this.model.children.length === 0) {
      Text(this.model.snapshot.text)
        .fontSize(this.model.snapshot.fontSize + 'vp')
        .fontWeight(this.model.snapshot.fontWeight)
        .fontFamily(this.model.snapshot.fontFamily)
        .fontColor(this.color(this.model.snapshot.foreground, this.isDark ? '#ffffffff' : '#ff000000'))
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
      .onClick(() => this.action(1))
      .onHover((hovered: boolean) => this.action(hovered ? 2 : 3))
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) this.action(4);
        if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.action(5);
      })
      .onFocus(() => this.action(8))
      .onBlur(() => this.action(9))
    } else if (this.model.snapshot.kind === 'dragArea') {
      // Transparent hit region over the content: cursor drags (crop frame,
      // marquee, canvas move) need a pointer stream, not a tap. Points are sent
      // in root space like the Android host does, so the same DragGesture code
      // sees the same coordinates on both platforms.
      //
      // A drag area can be disabled with allowsHitTesting(false) (e.g. the
      // canvas under an open inspector). Honour it here: ArkUI's Transparent
      // mode would otherwise keep forwarding touches to the canvas even when
      // the Swift side has taken it out of hit-testing, so a slider drag or a
      // layer-list scroll would also pan the document. This matches the Apple
      // hosts, where a disabled hit region never receives the gesture.
      Stack({ alignContent: Alignment.TopStart }) {
        this.content()
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(this.model.snapshot.hitTesting && this.model.snapshot.enabled
        ? HitTestMode.Transparent : HitTestMode.None)
      .onTouch((event: TouchEvent) => {
        if (!this.model.snapshot.hitTesting || !this.model.snapshot.enabled
          || event.touches.length === 0) return;
        const touch = event.touches[0];
        const pointX = this.model.snapshot.x + touch.x;
        const pointY = this.model.snapshot.y + touch.y;
        const phase = event.type === TouchType.Down ? 2
          : (event.type === TouchType.Up || event.type === TouchType.Cancel) ? 3 : 1;
        this.emitEvent(this.model.snapshot.id, 20, `${phase}|${pointX}|${pointY}`);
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
    .borderRadius(this.resolvedRadius())
    .clip(this.model.snapshot.clip && !this.model.snapshot.clipPath)
    .backgroundEffect(this.model.snapshot.backdropBlurRadius && this.model.snapshot.backdropBlurRadius > 0
      ? {
          radius: this.model.snapshot.backdropBlurRadius,
          saturation: 1.35,
          brightness: 1.0,
          color: '#00000000',
          policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
        }
      : undefined)
    .attributeModifier(this.resolveEffectModifier())
    .opacity(this.parentOpacity > 0 ? Math.min(1, this.model.snapshot.opacity / this.parentOpacity) : 0)
    .enabled(this.model.snapshot.enabled)
    .hitTestBehavior(this.model.snapshot.hitTesting ? HitTestMode.Transparent : HitTestMode.None)
  }
}

@Component
struct NavStackHost {
  @ObjectLink @Watch('syncNavStack') model: GalleryModel;
  @Consume('uiStyle') uiStyle: string;
  @Consume('surfaceId') surfaceId: number;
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
    const pageModel = this.model.children.length > 0 ? this.model.children[0] : undefined;
    if (!pageModel) return;

    const existing = this.pageCache.get(pageKey);
    if (existing && existing !== pageModel) {
      const mountedNames = this.pageInfos.getAllPathName();
      if (pageKey === '0' || mountedNames.includes(pageKey)) {
        existing.snapshot = pageModel.snapshot;
        existing.setChildrenIfChanged(pageModel.children);
      }
    }
    this.pageCache.set(pageKey, pageModel);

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
        if (this.surfaceId === 0) {
          nativeApp.appEvent(this.model.snapshot.id, 14, '');
        } else {
          nativeApp.surfaceEvent(this.surfaceId, this.model.snapshot.id, 14, '');
        }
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
struct Index {
  @State private tree: GalleryModel | undefined = undefined;
  @State private windowTransparent: boolean = false;
  @State private windowBleed: number = 0;
  @State private windowCornerRadius: number = 0;
  @State private contentWidth: number = 0;
  @State private contentHeight: number = 0;
  @Provide('uiStyle') uiStyle: string = '{{INITIAL_UI_STYLE}}';
  @Provide('isDesktop') isDesktop: boolean = {{IS_DESKTOP}};
  @Provide('surfaceId') surfaceId: number = 0;
  @Provide('effectiveDark') effectiveDark: boolean = false;
  @StorageProp('crossSwiftIsDark') @Watch('onColorModeChange') isDark: boolean = false;
  private mounted: boolean = false;
  private modelById: Map<number, GalleryModel> = new Map<number, GalleryModel>();
  private sessionGeneration: number = -1;
  private awaitingFullSync: boolean = false;
  private frameSync: displaySync.DisplaySync | undefined = undefined;
  private frameSyncRunning: boolean = false;
  private onFrameSync: (info: displaySync.IntervalInfo) => void = (_info: displaySync.IntervalInfo): void => {
    if (this.mounted && this.frameSyncRunning) {
      this.emitEvent(0, 18, '');
    }
  };

  aboutToAppear(): void {
    const storage = this.getUIContext().getSharedLocalStorage();
    const id = storage?.get<number>('crossSwiftSurfaceId');
    this.surfaceId = typeof id === 'number' ? id : 0;
    this.effectiveDark = this.isDark;
  }

  private emitEvent(id: number, event: number, text: string): void {
    if (this.surfaceId === 0) {
      nativeApp.appEvent(id, event, text);
    } else {
      nativeApp.surfaceEvent(this.surfaceId, id, event, text);
    }
  }

  private syncAnimationDriver(active: boolean): void {
    if (active === this.frameSyncRunning) return;
    if (active) {
      if (!this.frameSync) {
        try {
          const sync = displaySync.create();
          sync.setExpectedFrameRateRange({ expected: 120, min: 0, max: 120 });
          sync.on('frame', this.onFrameSync);
          this.frameSync = sync;
        } catch (_err) {
          return;
        }
      }
      const sync = this.frameSync;
      if (!sync) return;
      this.frameSyncRunning = true;
      try {
        sync.start();
      } catch (_err) {
        this.frameSyncRunning = false;
      }
    } else {
      this.frameSyncRunning = false;
      const sync = this.frameSync;
      if (sync) {
        try {
          sync.stop();
        } catch (_err) {
        }
      }
    }
  }

  private stopAnimationDriver(): void {
    this.frameSyncRunning = false;
    const sync = this.frameSync;
    if (sync) {
      try {
        sync.stop();
        sync.off('frame', this.onFrameSync);
      } catch (_err) {
      }
      this.frameSync = undefined;
    }
  }

  private resolveChildModels(ids: number[], lookup: Map<number, GalleryModel>): GalleryModel[] {
    const resolved: GalleryModel[] = [];
    for (let i = 0; i < ids.length; i++) {
      const child = lookup.get(ids[i]);
      if (child) resolved.push(child);
    }
    return resolved;
  }

  private applyEnvelope(envelope: HarmonyFrameEnvelope): void {
    this.windowTransparent = Boolean(envelope.windowTransparent);
    this.windowBleed = envelope.windowBleed ?? 0;
    const contentH = envelope.contentHeight ?? 0;
    this.windowCornerRadius = envelope.windowCornerRadius ?? (contentH >= 120 ? 26 : 0);
    if (typeof envelope.isDark === 'boolean') {
      this.effectiveDark = envelope.isDark;
    }
    this.contentWidth = envelope.contentWidth ?? 0;
    this.contentHeight = contentH;
    this.syncAnimationDriver(Boolean(envelope.hasActiveAnimations));

    const incomingGen = typeof envelope.sessionGeneration === 'number' ? envelope.sessionGeneration : -1;
    const generationMismatch = incomingGen >= 0 &&
      this.sessionGeneration >= 0 &&
      incomingGen !== this.sessionGeneration;

    if (envelope.mode === 'noop') {
      if ((this.modelById.size === 0 || generationMismatch) && this.mounted && !this.awaitingFullSync) {
        this.awaitingFullSync = true;
        this.emitEvent(0, 19, '');
      }
      return;
    }

    if (envelope.mode === 'full') {
      this.awaitingFullSync = false;
      if (incomingGen >= 0) {
        this.sessionGeneration = incomingGen;
      }
      const nextModels = new Map<number, GalleryModel>();
      const upserts = envelope.upserts ?? [];
      for (let i = 0; i < upserts.length; i++) {
        const snap = hydrateGalleryNode(upserts[i]);
        const retained = this.modelById.get(snap.id);
        if (retained) {
          retained.snapshot = snap;
          nextModels.set(snap.id, retained);
        } else {
          nextModels.set(snap.id, new GalleryModel(snap, []));
        }
      }
      const orderMap = new Map<number, number[]>();
      const childOrders = envelope.childOrders ?? [];
      for (let i = 0; i < childOrders.length; i++) {
        orderMap.set(childOrders[i].id, childOrders[i].children);
      }
      nextModels.forEach((model: GalleryModel, id: number) => {
        const childIds = orderMap.get(id);
        if (childIds && childIds.length > 0) {
          model.setChildrenIfChanged(this.resolveChildModels(childIds, nextModels));
        } else {
          model.setChildrenIfChanged([]);
        }
      });
      this.modelById = nextModels;
      const root = envelope.rootId !== undefined ? this.modelById.get(envelope.rootId) : undefined;
      if (root && this.tree !== root) {
        const firstMount = this.tree === undefined;
        this.tree = root;
        if (firstMount) {
          hilog.info(0x0000, 'CrossSwiftUI', 'CROSSSWIFT_HARMONY mounted surface=%{public}d', this.surfaceId);
        }
      }
      return;
    }

    if (envelope.mode === 'delta') {
      if (this.modelById.size === 0 || generationMismatch) {
        this.modelById.clear();
        this.tree = undefined;
        this.sessionGeneration = -1;
        if (this.mounted && !this.awaitingFullSync) {
          this.awaitingFullSync = true;
          this.emitEvent(0, 19, '');
        }
        return;
      }
      if (incomingGen >= 0) {
        this.sessionGeneration = incomingGen;
      }
      const removes = envelope.removes ?? [];
      for (let i = 0; i < removes.length; i++) {
        this.modelById.delete(removes[i]);
      }
      const upserts = envelope.upserts ?? [];
      for (let i = 0; i < upserts.length; i++) {
        const snap = hydrateGalleryNode(upserts[i]);
        const retained = this.modelById.get(snap.id);
        if (retained) {
          retained.snapshot = snap;
        } else {
          this.modelById.set(snap.id, new GalleryModel(snap, []));
        }
      }
      const childOrders = envelope.childOrders ?? [];
      for (let i = 0; i < childOrders.length; i++) {
        const patch = childOrders[i];
        const parent = this.modelById.get(patch.id);
        if (parent) {
          parent.setChildrenIfChanged(this.resolveChildModels(patch.children, this.modelById));
        }
      }
      const root = envelope.rootId !== undefined ? this.modelById.get(envelope.rootId) : undefined;
      if (root && this.tree !== root) {
        this.tree = root;
      }
    }
  }

  onColorModeChange(): void {
    this.effectiveDark = this.isDark;
    if (this.mounted) {
      nativeApp.setColorScheme(this.isDark);
    }
  }

  private dispatchKey(event: KeyEvent): void {
    if (event.type !== KeyType.Down || !this.mounted) return;
    let mapped = 0;
    if (event.keyCode === 2070) mapped = 27;       // Escape
    else if (event.keyCode === 2012) mapped = 38;  // Up
    else if (event.keyCode === 2013) mapped = 40;  // Down
    else if (event.keyCode === 2049) mapped = 9;   // Tab
    else if (event.keyCode === 2054 || event.keyCode === 2119) mapped = 13; // Enter
    if (mapped !== 0) {
      this.emitEvent(0, 17, String(mapped));
    }
  }

  aboutToDisappear(): void {
    this.stopAnimationDriver();
    this.modelById.clear();
    this.tree = undefined;
    this.sessionGeneration = -1;
    this.awaitingFullSync = false;
    if (this.mounted) {
      if (this.surfaceId === 0) {
        nativeApp.unmountApp();
      } else {
        nativeApp.unmountSurface(this.surfaceId);
      }
    }
    this.mounted = false;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.tree && this.windowTransparent) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#00000000')
          .onClick(() => {
            if (this.mounted) {
              this.emitEvent(0, 17, '27');
            }
          })
        Stack({ alignContent: Alignment.TopStart }) {
          GalleryElement({ model: this.tree })
        }
        .width(this.contentWidth > 0 ? this.contentWidth : '100%')
        .height(this.contentHeight > 0 ? this.contentHeight : '100%')
        .position({ x: this.windowBleed, y: this.windowBleed })
        .borderRadius(this.windowCornerRadius)
        .shadow(this.windowCornerRadius > 0
          ? {
              radius: this.getUIContext().vp2px(this.windowCornerRadius >= 20 ? 26 : 18),
              color: this.effectiveDark ? '#70000000' : '#2e000000',
              offsetX: 0,
              offsetY: this.getUIContext().vp2px(this.windowCornerRadius >= 20 ? 8 : 5),
              fill: false
            }
          : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
      } else if (this.tree) {
        GalleryElement({ model: this.tree })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(
      this.windowTransparent
        ? '#00000000'
        : (this.isDesktop
            ? (this.effectiveDark ? '#ff1b1b1f' : '#fff6f6f8')
            : (this.effectiveDark ? '#ff1e1e22' : (this.uiStyle === 'ios' ? '#fff2f2f7' : '#fff1f3f5')))
    )
    .onKeyEvent((event: KeyEvent) => this.dispatchKey(event))
    .onAreaChange((_old: Area, area: Area) => {
      const width = Number(area.width);
      const height = Number(area.height);
      if (width <= 0 || height <= 0) return;
      if (this.mounted) {
        if (this.surfaceId === 0) {
          nativeApp.resizeApp(width, height);
        } else {
          nativeApp.resizeSurface(this.surfaceId, width, height);
        }
      } else {
        this.mounted = true;
        const onTree = (json: string): void => {
          const envelope = JSON.parse(json) as HarmonyFrameEnvelope;
          if (envelope.mode === 'noop' || envelope.mode === 'full' || envelope.mode === 'delta') {
            this.applyEnvelope(envelope);
            return;
          }
          const snapshot = hydrateGalleryNode(JSON.parse(json) as RawGalleryNode);
          this.windowTransparent = Boolean(snapshot.windowTransparent);
          this.windowBleed = snapshot.windowBleed ?? 0;
          this.windowCornerRadius = snapshot.windowCornerRadius ?? (snapshot.height >= 120 ? 26 : 0);
          if (typeof snapshot.isDark === 'boolean') {
            this.effectiveDark = snapshot.isDark;
          }
          this.contentWidth = snapshot.width;
          this.contentHeight = snapshot.height;
          if (this.tree && this.tree.snapshot.id === snapshot.id) {
            this.tree.update(snapshot);
          } else {
            this.tree = new GalleryModel(snapshot);
            hilog.info(0x0000, 'CrossSwiftUI', 'CROSSSWIFT_HARMONY mounted surface=%{public}d', this.surfaceId);
          }
        };
        const scale = this.getUIContext().vp2px(1);
        if (this.surfaceId === 0) {
          nativeApp.mountApp(onTree, width, height, scale);
        } else {
          nativeApp.mountSurface(this.surfaceId, onTree, width, height, scale);
        }
        nativeApp.setColorScheme(this.isDark);
      }
    })
  }
}
