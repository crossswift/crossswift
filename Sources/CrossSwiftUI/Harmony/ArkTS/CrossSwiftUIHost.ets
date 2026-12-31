import curves from '@ohos.curves';
import inputMethod from '@ohos.inputMethod';
import { displaySync } from '@kit.ArkGraphics2D';
import {
  LengthMetrics,
  PathShape,
  window
} from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { image } from '@kit.ImageKit';
import nativeApp from 'lib{{NATIVE_LIB_NAME}}.so';

// Empty unless the app opts in with HARMONY_SURFACE_LIBRARY. The named module
// must register an XComponent surface with the engine.
const NATIVE_SURFACE_LIBRARY: string = '{{NATIVE_SURFACE_LIB_NAME}}';

function formatArgb(value: number | undefined, fallback: string): string {
  if (value === undefined || value < 0) return fallback;
  return '#' + (value >>> 0).toString(16).padStart(8, '0');
}

function argbWithAlpha(argb: number, alphaByte: number): string {
  const rgb = (argb >>> 0) & 0x00ffffff;
  const combined = (((alphaByte & 0xff) << 24) | rgb) >>> 0;
  return '#' + combined.toString(16).padStart(8, '0');
}

function colorLuminance(argb: number): number {
  const u = argb >>> 0;
  const r = (u >>> 16) & 0xff;
  const g = (u >>> 8) & 0xff;
  const b = u & 0xff;
  return 0.299 * r + 0.587 * g + 0.114 * b;
}

function onAccentInk(argb: number | undefined): string {
  if (argb === undefined || argb < 0) return '#ffffffff';
  return colorLuminance(argb) > 168 ? '#ff111c2e' : '#ffffffff';
}

function scaleSvgPathToPx(pathData: string, scale: number): string {
  if (!pathData || pathData.length === 0 || !Number.isFinite(scale) || scale <= 0 || Math.abs(scale - 1) < 0.001) {
    return pathData;
  }
  let out = '';
  let i = 0;
  const n = pathData.length;
  while (i < n) {
    const ch = pathData.charCodeAt(i);
    const isNumStart = (ch >= 48 && ch <= 57) || ch === 45 || ch === 43 || ch === 46;
    if (isNumStart) {
      let j = i + 1;
      while (j < n) {
        const c = pathData.charCodeAt(j);
        if ((c >= 48 && c <= 57) || c === 46) {
          j++;
        } else if ((c === 101 || c === 69) && j + 1 < n) {
          j++;
          const next = pathData.charCodeAt(j);
          if (next === 43 || next === 45) j++;
        } else {
          break;
        }
      }
      const token = pathData.substring(i, j);
      const val = Number(token);
      if (!Number.isNaN(val)) {
        const scaled = Math.round(val * scale * 100) / 100;
        out += String(scaled);
      } else {
        out += token;
      }
      i = j;
    } else {
      out += pathData.charAt(i);
      i++;
    }
  }
  return out;
}

interface TabIconVectorLayer {
  commands?: number[];
  svgPath?: string;
  fill?: number;
  stroke?: number;
  strokeWidth?: number;
}

interface TabIconVector {
  bounds?: number[];
  layers?: TabIconVectorLayer[];
}

function dateFromEpochSec(sec: number | undefined): Date {
  if (sec === undefined || !Number.isFinite(sec) || sec <= 1) {
    return new Date();
  }
  return new Date(sec * 1000);
}

function datePickerStartDate(minSec: number | undefined, maxSec: number | undefined): Date {
  if (minSec !== undefined && maxSec !== undefined && maxSec > minSec && minSec > 1) {
    return new Date(minSec * 1000);
  }
  if (minSec !== undefined && Number.isFinite(minSec) && minSec > 1) {
    return new Date(minSec * 1000);
  }
  return new Date('1970-01-01T00:00:00');
}

function datePickerEndDate(minSec: number | undefined, maxSec: number | undefined): Date {
  if (minSec !== undefined && maxSec !== undefined && maxSec > minSec && maxSec > 1) {
    return new Date(maxSec * 1000);
  }
  if (maxSec !== undefined && Number.isFinite(maxSec) && maxSec > 1) {
    return new Date(maxSec * 1000);
  }
  return new Date('2100-12-31T23:59:59');
}

function transformSvgPathToBoxPx(
  pathData: string,
  minX: number,
  minY: number,
  vbW: number,
  vbH: number,
  targetVp: number,
  pxScale: number
): string {
  if (!pathData || pathData.length === 0) return '';
  const safeW = Math.max(0.001, vbW);
  const safeH = Math.max(0.001, vbH);
  const scale = Math.min(targetVp / safeW, targetVp / safeH);
  const tx = (targetVp - safeW * scale) * 0.5 - minX * scale;
  const ty = (targetVp - safeH * scale) * 0.5 - minY * scale;
  const totalScale = scale * pxScale;
  const txPx = tx * pxScale;
  const tyPx = ty * pxScale;
  let out = '';
  let i = 0;
  let coordIdx = 0;
  const n = pathData.length;
  while (i < n) {
    const ch = pathData.charCodeAt(i);
    const isNumStart = (ch >= 48 && ch <= 57) || ch === 45 || ch === 43 || ch === 46;
    if (isNumStart) {
      let j = i + 1;
      while (j < n) {
        const c = pathData.charCodeAt(j);
        if ((c >= 48 && c <= 57) || c === 46) {
          j++;
        } else if ((c === 101 || c === 69) && j + 1 < n) {
          j++;
          const next = pathData.charCodeAt(j);
          if (next === 43 || next === 45) j++;
        } else {
          break;
        }
      }
      const token = pathData.substring(i, j);
      const val = Number(token);
      if (!Number.isNaN(val)) {
        const mapped = (coordIdx % 2 === 0) ? (val * totalScale + txPx) : (val * totalScale + tyPx);
        out += String(Math.round(mapped * 100) / 100);
        coordIdx++;
      } else {
        out += token;
      }
      i = j;
    } else {
      if ((ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122)) {
        coordIdx = 0;
      }
      out += pathData.charAt(i);
      i++;
    }
  }
  return out;
}

function tabVectorLayerCommandsPx(vec: TabIconVector, layer: TabIconVectorLayer, targetVp: number, pxScale: number): string {
  const raw = layer.svgPath ?? '';
  if (raw.length === 0) return '';
  const b = vec.bounds;
  const minX = b && b.length >= 4 ? b[0] : 0;
  const minY = b && b.length >= 4 ? b[1] : 0;
  const vbW = b && b.length >= 4 ? b[2] : 24;
  const vbH = b && b.length >= 4 ? b[3] : 24;
  return transformSvgPathToBoxPx(raw, minX, minY, vbW, vbH, targetVp, pxScale);
}

function isTabVectorLayerStroked(layer: TabIconVectorLayer): boolean {
  return layer.stroke !== undefined && (layer.strokeWidth ?? 0) > 0;
}

function tabVectorLayerStrokeWidthVp(vec: TabIconVector, layer: TabIconVectorLayer, targetVp: number): number {
  const b = vec.bounds;
  const vbW = b && b.length >= 4 ? Math.max(0.001, b[2]) : 24;
  const vbH = b && b.length >= 4 ? Math.max(0.001, b[3]) : 24;
  const scale = Math.min(targetVp / vbW, targetVp / vbH);
  return Math.max(1.2, (layer.strokeWidth ?? 1.8) * scale);
}

function hasValidTabVector(v: TabIconVector | null | undefined): boolean {
  if (!v || !v.layers || v.layers.length === 0) return false;
  for (let i = 0; i < v.layers.length; i++) {
    if (v.layers[i].svgPath && (v.layers[i].svgPath as string).length > 0) return true;
  }
  return false;
}

function tabIconSvg24(symbolName: string): string {
  const base = symbolName.replace('.fill', '').replace('.filled', '');
  if (base === 'square.grid.2x2' || base === 'rectangle.grid.2x2') {
    return 'M4.5 3 L9 3 C9.83 3 10.5 3.67 10.5 4.5 L10.5 9 C10.5 9.83 9.83 10.5 9 10.5 L4.5 10.5 C3.67 10.5 3 9.83 3 9 L3 4.5 C3 3.67 3.67 3 4.5 3 Z '
      + 'M15 3 L19.5 3 C20.33 3 21 3.67 21 4.5 L21 9 C21 9.83 20.33 10.5 19.5 10.5 L15 10.5 C14.17 10.5 13.5 9.83 13.5 9 L13.5 4.5 C13.5 3.67 14.17 3 15 3 Z '
      + 'M4.5 13.5 L9 13.5 C9.83 13.5 10.5 14.17 10.5 15 L10.5 19.5 C10.5 20.33 9.83 21 9 21 L4.5 21 C3.67 21 3 20.33 3 19.5 L3 15 C3 14.17 3.67 13.5 4.5 13.5 Z '
      + 'M15 13.5 L19.5 13.5 C20.33 13.5 21 14.17 21 15 L21 19.5 C21 20.33 20.33 21 19.5 21 L15 21 C14.17 21 13.5 20.33 13.5 19.5 L13.5 15 C13.5 14.17 14.17 13.5 15 13.5 Z';
  }
  if (base === 'paintpalette' || base === 'swatchpalette') {
    return 'M12 2.5 C6.75 2.5 2.5 6.75 2.5 12 C2.5 17.25 6.75 21.5 12 21.5 C13.38 21.5 14.5 20.38 14.5 19 C14.5 18.38 14.26 17.81 13.87 17.37 C13.5 16.96 13.27 16.41 13.27 15.81 C13.27 14.53 14.31 13.5 15.59 13.5 L17.5 13.5 C19.71 13.5 21.5 11.71 21.5 9.5 C21.5 5.63 17.25 2.5 12 2.5 Z '
      + 'M7.5 10.5 C7.5 11.05 7.05 11.5 6.5 11.5 C5.95 11.5 5.5 11.05 5.5 10.5 C5.5 9.95 5.95 9.5 6.5 9.5 C7.05 9.5 7.5 9.95 7.5 10.5 Z '
      + 'M10.5 7 C10.5 7.55 10.05 8 9.5 8 C8.95 8 8.5 7.55 8.5 7 C8.5 6.45 8.95 6 9.5 6 C10.05 6 10.5 6.45 10.5 7 Z '
      + 'M15.5 7 C15.5 7.55 15.05 8 14.5 8 C13.95 8 13.5 7.55 13.5 7 C13.5 6.45 13.95 6 14.5 6 C15.05 6 15.5 6.45 15.5 7 Z '
      + 'M18.5 10.5 C18.5 11.05 18.05 11.5 17.5 11.5 C16.95 11.5 16.5 11.05 16.5 10.5 C16.5 9.95 16.95 9.5 17.5 9.5 C18.05 9.5 18.5 9.95 18.5 10.5 Z';
  }
  if (base === 'house') {
    return 'M3 11 L12 3.5 L21 11 M5.5 9.5 L5.5 20.5 L18.5 20.5 L18.5 9.5 M10 20.5 L10 14.5 L14 14.5 L14 20.5';
  }
  if (base === 'magnifyingglass') {
    return 'M11 4 C7.13 4 4 7.13 4 11 C4 14.87 7.13 18 11 18 C14.87 18 18 14.87 18 11 C18 7.13 14.87 4 11 4 Z M16.2 16.2 L20.5 20.5';
  }
  if (base === 'gear' || base === 'gearshape') {
    return 'M12 8.5 C10.07 8.5 8.5 10.07 8.5 12 C8.5 13.93 10.07 15.5 12 15.5 C13.93 15.5 15.5 13.93 15.5 12 C15.5 10.07 13.93 8.5 12 8.5 Z '
      + 'M12 3 L12 5.2 M12 18.8 L12 21 M3 12 L5.2 12 M18.8 12 L21 12 M5.6 5.6 L7.2 7.2 M16.8 16.8 L18.4 18.4 M18.4 5.6 L16.8 7.2 M7.2 16.8 L5.6 18.4';
  }
  if (base === 'person') {
    return 'M12 4 C9.79 4 8 5.79 8 8 C8 10.21 9.79 12 12 12 C14.21 12 16 10.21 16 8 C16 5.79 14.21 4 12 4 Z M4.5 20.5 C4.5 16.9 7.86 14.5 12 14.5 C16.14 14.5 19.5 16.9 19.5 20.5';
  }
  if (base === 'star') {
    return 'M12 3 L14.8 8.7 L21 9.6 L16.5 14 L17.6 20.2 L12 17.3 L6.4 20.2 L7.5 14 L3 9.6 L9.2 8.7 Z';
  }
  if (base === 'folder') {
    return 'M3 6.5 C3 5.4 3.9 4.5 5 4.5 L9.5 4.5 L11.5 7 L19 7 C20.1 7 21 7.9 21 9 L21 17.5 C21 18.6 20.1 19.5 19 19.5 L5 19.5 C3.9 19.5 3 18.6 3 17.5 Z';
  }
  if (base === 'list.bullet') {
    return 'M9 6 L20 6 M9 12 L20 12 M9 18 L20 18 M4.5 6 L5.5 6 M4.5 12 L5.5 12 M4.5 18 L5.5 18';
  }
  return 'M12 3.5 C7.3 3.5 3.5 7.3 3.5 12 C3.5 16.7 7.3 20.5 12 20.5 C16.7 20.5 20.5 16.7 20.5 12 C20.5 7.3 16.7 3.5 12 3.5 Z';
}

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
  keyboardType?: string;
  autocapitalization?: string;
  submitLabel?: string;
  boundFocus?: boolean;
  plainTextField?: boolean;
  dark?: boolean;
  magnifiable?: boolean;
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
  scrollBottomInset?: number;
  scrollDismissesKeyboard?: string;
  selected: boolean;
  enabled: boolean;
  hitTesting: boolean;
  gradientKind?: string;
  gradientAngle?: number;
  gradientColors?: number[];
  boolValue?: boolean;
  doubleValue?: number;
  dateOffsetSeconds?: number;
  minValue?: number;
  maxValue?: number;
  stepValue?: number;
  intValue?: number;
  sheetDragging?: boolean;
  items?: string[];
  itemIcons?: string[];
  itemIconVectors?: (TabIconVector | null)[];
  title?: string;
  subtitle?: string;
  styleName?: string;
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
  keyboardType?: string;
  autocapitalization?: string;
  submitLabel?: string;
  boundFocus?: boolean;
  plainTextField?: boolean;
  dark?: boolean;
  magnifiable?: boolean;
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
  scrollBottomInset?: number;
  scrollDismissesKeyboard?: string;
  selected?: boolean;
  enabled?: boolean;
  hitTesting?: boolean;
  gradientKind?: string;
  gradientAngle?: number;
  gradientColors?: number[];
  boolValue?: boolean;
  doubleValue?: number;
  dateOffsetSeconds?: number;
  minValue?: number;
  maxValue?: number;
  stepValue?: number;
  intValue?: number;
  sheetDragging?: boolean;
  items?: string[];
  itemIcons?: string[];
  itemIconVectors?: (TabIconVector | null)[];
  title?: string;
  subtitle?: string;
  styleName?: string;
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
  dismissKeyboardToken?: number;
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
    keyboardType: raw.keyboardType,
    autocapitalization: raw.autocapitalization,
    submitLabel: raw.submitLabel,
    boundFocus: raw.boundFocus,
    plainTextField: raw.plainTextField,
    dark: raw.dark,
    magnifiable: raw.magnifiable ?? false,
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
    scrollBottomInset: raw.scrollBottomInset,
    scrollDismissesKeyboard: raw.scrollDismissesKeyboard,
    selected: raw.selected ?? false,
    enabled: raw.enabled ?? true,
    hitTesting: raw.hitTesting ?? true,
    gradientKind: raw.gradientKind,
    gradientAngle: raw.gradientAngle,
    gradientColors: raw.gradientColors,
    boolValue: raw.boolValue ?? false,
    doubleValue: raw.doubleValue ?? 0,
    dateOffsetSeconds: raw.dateOffsetSeconds,
    minValue: raw.minValue ?? 0,
    maxValue: raw.maxValue ?? 1,
    stepValue: raw.stepValue ?? 0,
    intValue: raw.intValue ?? 0,
    sheetDragging: raw.sheetDragging,
    items: raw.items,
    itemIcons: raw.itemIcons,
    itemIconVectors: raw.itemIconVectors,
    title: raw.title,
    subtitle: raw.subtitle,
    styleName: raw.styleName,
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

  // A presentation can remount the ArkUI view while retaining the Swift node.
  private tabs?: Map<number, TabScrollPositions>;

  positionsForTab(index: number): TabScrollPositions {
    if (!this.tabs) this.tabs = new Map<number, TabScrollPositions>();
    let positions = this.tabs.get(index);
    if (!positions) {
      positions = new TabScrollPositions();
      this.tabs.set(index, positions);
    }
    return positions;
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
  private pxScale: number;
  private resetClipShape: boolean;
  private resetShadow: boolean;
  private resetRotate: boolean;
  private resetScale: boolean;
  private resetBlur: boolean;
  private resetGrayscale: boolean;

  constructor(
    snap: GalleryNode,
    pxScale: number,
    resetClipShape: boolean,
    resetShadow: boolean,
    resetRotate: boolean,
    resetScale: boolean,
    resetBlur: boolean,
    resetGrayscale: boolean
  ) {
    this.snap = snap;
    this.pxScale = pxScale;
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
      instance.clipShape(new PathShape({ commands: scaleSvgPathToPx(snap.clipPath, this.pxScale) }));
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

// The host may reuse node IDs across tabs. Scope scroll positions to the tab
// and keep per-frame offsets out of observable component state.
class TabScrollPositions {
  offsets: Map<string, number> = new Map<string, number>();
}

@Component
struct TabPage {
  @ObjectLink model: GalleryModel;
  @Prop topSafeExt: number = 0;
  @Provide({ allowOverride: 'tabBarInset' }) tabBarInset: number = 0;
  @Provide({ allowOverride: 'tabScrollPositions' }) positions: TabScrollPositions = new TabScrollPositions();

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach(this.model.children, (child: GalleryModel) => {
        GalleryElement({
          model: child,
          parentX: this.model.snapshot.x,
          parentY: this.model.snapshot.y - this.topSafeExt,
          parentOpacity: this.model.snapshot.opacity
        })
      }, (child: GalleryModel) => String(child.snapshot.id))
    }
    .width('100%')
    .height('100%')
    .clip(true)
  }
}

// Keep the scroll negotiation local to one sheet. The list owns upward drags at
// the last detent and downward drags until it reaches its top.
class SheetScrollGate {
  enabled: boolean = false;
  canGrow: boolean = false;
  listDrag?: number;

  consume(x: number, y: number, state: ScrollState, position: number): OffsetResult {
    if (state !== ScrollState.Scroll) return { xOffset: x, yOffset: y };
    const drag = this.listDrag ?? 0;
    const scroll = drag !== 0 || (y > 0 && this.canGrow) ? 0 : Math.max(y, -Math.max(0, position));
    this.listDrag = drag - (y - scroll);
    return { xOffset: x, yOffset: scroll };
  }
}

@Component
struct SheetPanel {
  @Consume('isDesktop') isDesktop: boolean;
  @Consume('pxScale') pxScale: number;
  @ObjectLink @Watch('syncDetents') model: GalleryModel;
  @Prop dark: boolean;
  @Provide({ allowOverride: 'sheetDrag' }) gate: SheetScrollGate = new SheetScrollGate();
  private displacement: number = 0;
  private usingHandle: boolean = false;
  emitEvent: (id: number, event: number, text: string) => void = () => {};

  aboutToAppear(): void {
    this.syncDetents();
  }

  private glassSheet(): boolean {
    if (this.isDesktop || this.model.snapshot.styleName === 'fullScreenCover') return false;
    const alpha = (this.model.snapshot.background ?? 0xff000000) >>> 24;
    return alpha > 0 && alpha < 255;
  }

  private syncDetents(): void {
    const snap = this.model.snapshot;
    const count = snap.items?.length ?? 0;
    this.gate.enabled = snap.styleName !== 'fullScreenCover' && count > 1;
    this.gate.canGrow = (snap.intValue ?? 0) + 1 < count;
  }

  private updateDrag(event: GestureEvent): void {
    if (!this.gate.enabled && !this.usingHandle) return;
    const dy = this.gate.listDrag ?? event.offsetY;
    const displacement = this.gate.canGrow ? dy : Math.max(0, dy);
    if (Math.abs(displacement - this.displacement) < 0.5) return;
    this.displacement = displacement;
    if (this.gate.enabled) this.emitEvent(this.model.snapshot.id, 11, String(displacement));
  }

  private finishDrag(cancelled: boolean, velocityY: number = 0): void {
    const dy = this.displacement;
    this.displacement = 0;
    this.gate.listDrag = undefined;
    this.usingHandle = false;
    if (dy === 0) return;
    const current = this.model.snapshot.intValue ?? 0;
    const projected = dy + Math.max(-60, Math.min(60, velocityY * 0.12));
    if (!cancelled && dy < -8 && projected < -32 && this.gate.canGrow) {
      this.emitEvent(this.model.snapshot.id, 12, String(current + 1));
    } else if (!cancelled && dy > 8 && projected > 32 && current > 0) {
      this.emitEvent(this.model.snapshot.id, 12, String(current - 1));
    } else if (!cancelled && dy > 80 && projected > 32 && current <= 0) {
      this.emitEvent(0, 17, '27');
    } else {
      this.emitEvent(this.model.snapshot.id, 20, '0');
    }
  }

  build() {
    Column() {
      if (this.model.snapshot.styleName !== 'fullScreenCover' && (this.model.snapshot.boolValue ?? false)) {
        Row() {
          Row()
            .width(38)
            .height(5)
            .borderRadius(2.5)
            .backgroundColor(this.dark ? '#52ffffff' : '#3d000000')
        }
        .width('100%')
        .height(20)
        .onTouch((event: TouchEvent) => {
          this.usingHandle = event.type === TouchType.Down || event.type === TouchType.Move;
        })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          const detents = this.model.snapshot.items ?? [];
          if (detents.length > 1) {
            const cur = Math.max(0, this.model.snapshot.intValue ?? 0);
            const next = (cur + 1) % detents.length;
            this.emitEvent(this.model.snapshot.id, 12, String(next));
          }
        })
      }
      Stack({ alignContent: Alignment.TopStart }) {
        ForEach(this.model.children, (child: GalleryModel) => {
          GalleryElement({
            model: child,
            parentX: this.model.snapshot.x,
            parentY: this.model.snapshot.y + ((this.model.snapshot.styleName !== 'fullScreenCover' && (this.model.snapshot.boolValue ?? false)) ? 20 : 0),
            parentOpacity: this.model.snapshot.opacity
          })
        }, (child: GalleryModel) => String(child.snapshot.id))
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.model.snapshot.styleName === 'fullScreenCover'
      ? { topLeft: 0, topRight: 0, bottomLeft: 0, bottomRight: 0 }
      : { topLeft: 36, topRight: 36, bottomLeft: 36, bottomRight: 36 })
    .backgroundColor(this.isDesktop || this.model.snapshot.styleName === 'fullScreenCover'
      ? (this.dark ? '#ff1c1c1e' : '#fff2f2f7')
      : formatArgb(this.model.snapshot.background, this.dark ? '#ff1c1c1e' : '#fff2f2f7'))
    .backgroundEffect(this.glassSheet() ? {
      radius: 14 * this.pxScale, saturation: 1.55, brightness: 1,
      color: '#00000000', policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    } : undefined)
    .borderWidth(!this.isDesktop && this.model.snapshot.styleName !== 'fullScreenCover' ? 0.8 : 0)
    .borderColor({
      top: this.dark ? '#5cffffff' : '#f2ffffff', bottom: this.dark ? '#33ffffff' : '#99ffffff',
      left: this.dark ? '#24ffffff' : '#55ffffff', right: this.dark ? '#24ffffff' : '#55ffffff'
    })
    .shadow(this.model.snapshot.styleName === 'fullScreenCover'
      ? { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
      : { radius: 24, color: '#33000000', offsetX: 0, offsetY: -4 })
    .clip(true)
    .parallelGesture(
      PanGesture({ direction: PanDirection.Vertical })
        .onActionUpdate((event: GestureEvent) => this.updateDrag(event))
        .onActionEnd((event: GestureEvent) => this.finishDrag(false, event.velocityY))
        .onActionCancel(() => this.finishDrag(true))
    )
  }
}

@Component
struct GalleryElement {
  @ObjectLink @Watch('syncControlState') model: GalleryModel;
  @Prop parentX: number = 0;
  @Prop parentY: number = 0;
  @Prop parentOpacity: number = 1;
  @Prop navTopInset: number = 0;
  @Prop extraHeight: number = 0;
  @Prop yShift: number = 0;
  @Consume('isDesktop') isDesktop: boolean;
  @Consume('surfaceId') surfaceId: number;
  @Consume('effectiveDark') isDark: boolean;
  @Consume('themeDark') themeDark: boolean;
  @Consume('themeSurfaceBg') themeSurfaceBg: number;
  @Consume('themeAccent') themeAccent: number;
  @Consume('pxScale') pxScale: number;
  @Consume('safeTop') safeTop: number;
  @Consume('safeBottom') safeBottom: number;
  @Consume('viewportHeight') viewportHeight: number;
  @Consume('navigationTitleCollapsed') navigationTitleCollapsed: boolean;

  @Consume('tabBarInset') tabBarInset: number;
  @Consume('navigationKey') navigationKey: string;
  @Consume('navigationOrigin') navigationOrigin: number;
  @Consume('drawerShift') drawerShift: number;
  @State private topTravel: number = 0;
  @State private edgeBottom: number = 0;
  @State private pressedPart: number = -1;
  @Consume('tabScrollPositions') tabPositions: TabScrollPositions | undefined;
  private scroller: Scroller = new Scroller();

  private isNavigationScroll(): boolean {
    const snap = this.model.snapshot;
    return snap.kind === 'scroll' && (snap.styleName === 'navigationTitle' || snap.styleName === 'navigationContent');
  }

  private isPinnedDrawer(): boolean {
    return this.model.snapshot.kind === 'searchField' && this.model.snapshot.styleName === 'navigationBarDrawer.always';
  }

  private chromeLayer(): number {
    // Raise the drawer's padding wrapper too. The scroll view is its sibling.
    let item = this.model;
    while (item.snapshot.kind === 'group' && item.children.length === 1) item = item.children[0];
    return item.snapshot.kind === 'navBar' ||
      (item.snapshot.kind === 'searchField' && item.snapshot.styleName === 'navigationBarDrawer.always') ? 1 : 0;
  }

  private scrollKey(): string {
    // Swift recreates the scroll node when a tab remounts. Its destination key is stable.
    return this.isNavigationScroll() ? 'page:' + this.navigationKey : 'node:' + String(this.model.snapshot.id);
  }

  private savedOffset(): number {
    return this.tabPositions?.offsets.get(this.scrollKey()) ?? 0;
  }

  private scrollContentHeight(): number {
    const snap = this.model.snapshot;
    const child = this.model.children[0]?.snapshot;
    return child ? child.y - snap.y + child.height + (snap.scrollBottomInset ?? 0) : snap.height;
  }

  private updateScrollPosition(): void {
    if (!this.tabPositions && !this.isNavigationScroll()) return;
    // Overscroll is temporary. Keep its signed displacement for the pinned drawer,
    // but never restore it as the page's saved position.
    const travel = this.scroller.currentOffset().yOffset;
    const offset = Math.max(0, travel);
    this.tabPositions?.offsets.set(this.scrollKey(), offset);
    if (!this.isNavigationScroll()) return;
    const title = this.scrollingTitleHeight();
    const collapsed = title > 0 && offset >= title * 0.75;
    if (this.navigationTitleCollapsed !== collapsed) this.navigationTitleCollapsed = collapsed;
    const shift = Math.max(0, title - travel);
    if (this.drawerShift !== shift) this.drawerShift = shift;
    const snap = this.model.snapshot;
    const content = this.scrollContentHeight();
    this.topTravel = Math.min(offset, title + 24);
    this.edgeBottom = Math.min(1, Math.max(0, content + title - snap.height - offset) / 24);
  }

  private topStrength(): number {
    // Keep the large title legible until the inline title replaces it.
    const scale = this.scrollingTitleHeight() > 0 && !this.navigationTitleCollapsed ? 0.4 : 1;
    return scale * Math.min(1, this.topTravel / 24);
  }

  private titleOrigin(): number {
    return Math.min(this.safeTopExtension(), (this.navigationOrigin === 0 ? this.safeTop : 0) + (this.model.snapshot.doubleValue ?? 0));
  }

  private topEdge(): number {
    const bar = this.titleOrigin();
    const drawer = this.safeTopExtension() - bar;
    const pinned = Math.min(1, Math.max(0, this.topTravel - this.scrollingTitleHeight()) / 24);
    return bar + drawer * pinned;
  }

  private edgeBlur(): LinearGradientBlurOptions {
    const top = this.safeTopExtension();
    const viewport = Math.max(1, top + this.model.snapshot.height + this.safeBottomExtension());
    const start = Math.min(0.45, (this.topEdge() + 16) / viewport);
    const end = Math.max(0.55, 1 - this.safeBottomExtension() / viewport);
    const fade = 32 / viewport;
    return {
      direction: GradientDirection.Bottom,
      fractionStops: [[this.topStrength(), 0], [this.topStrength(), Math.max(0, start - 22 / viewport)], [0, start],
        [0, end], [this.edgeBottom, Math.min(1, end + fade)], [this.edgeBottom, 1]]
    };
  }

  @Builder
  private scrollEdges() {
    if (this.topTravel > 0) {
      Row()
        .width('100%')
        .height(this.topEdge() + 16)
        .linearGradient({ direction: GradientDirection.Bottom,
          colors: [[this.isAppDark() ? '#ff000000' : '#fff2f2f7', 0],
            [this.isAppDark() ? '#90000000' : '#90f2f2f7', 0.70],
            [this.isAppDark() ? '#00000000' : '#00f2f2f7', 1]] })
        .opacity(this.topStrength())
        .hitTestBehavior(HitTestMode.None)
    }
    if (this.edgeBottom > 0 && this.safeBottomExtension() > 0) {
      Row()
        .width('100%')
        .height(this.safeBottomExtension() + 6)
        .position({ x: 0, y: this.safeTopExtension() + this.model.snapshot.height - 6 })
        .linearGradient({ direction: GradientDirection.Bottom,
          colors: [[this.isAppDark() ? '#00000000' : '#00f2f2f7', 0],
            [this.isAppDark() ? '#80000000' : '#80f2f2f7', 0.58],
            [this.isAppDark() ? '#ff000000' : '#fff2f2f7', 1]] })
        .opacity(this.edgeBottom)
        .hitTestBehavior(HitTestMode.None)
    }
  }

  private pinchActive: boolean = false;
  private pinchInitialSpan: number = 1;
  private pinchLastScale: number = 1;
  private pinchLastTimeMs: number = 0;
  private pinchCenterX: number = 0;
  private pinchCenterY: number = 0;
  private editorFocused: boolean = false;
  private lastFocusRequest?: boolean;
  private buttonPressed: boolean = false;

  private syncControlState(): void {
    const snap = this.model.snapshot;
    if (!snap.enabled && this.pressedPart !== -1) this.pressedPart = -1;
    if ((!snap.enabled || !snap.hitTesting) && this.buttonPressed) {
      this.buttonPressed = false;
      this.emitEvent(snap.id, 5, '');
    }
    if (snap.kind !== 'editor' || snap.boundFocus === this.lastFocusRequest) return;
    this.lastFocusRequest = snap.boundFocus;
    if (snap.boundFocus === undefined || snap.boundFocus === this.editorFocused) return;
    const controller = this.getUIContext().getFocusController();
    if (snap.boundFocus) {
      controller.requestFocus('swift-editor-' + String(snap.id));
    } else {
      controller.clearFocus();
      try {
        inputMethod.getController().stopInputSession().catch(() => {});
      } catch (_err) {
      }
    }
  }

  private editorEnterKey(): EnterKeyType {
    switch (this.model.snapshot.submitLabel) {
      case 'next':
      case 'continue': return EnterKeyType.Next;
      case 'go':
      case 'join':
      case 'route': return EnterKeyType.Go;
      case 'send': return EnterKeyType.Send;
      case 'search': return EnterKeyType.Search;
      case 'return': return EnterKeyType.NEW_LINE;
      case 'done': return EnterKeyType.Done;
      default: return this.model.snapshot.multiline ? EnterKeyType.NEW_LINE : EnterKeyType.Done;
    }
  }

  @Consume('sheetDrag') sheetDrag: SheetScrollGate | undefined;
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
      this.pxScale,
      resetClipShape,
      resetShadow,
      resetRotate,
      resetScale,
      resetBlur,
      resetGrayscale
    );
  }

  private isAppDark(): boolean {
    return this.model.snapshot.dark ?? this.themeDark;
  }

  private activeAccentNum(): number | undefined {
    if (this.model.snapshot.tint !== undefined) return this.model.snapshot.tint;
    return this.themeAccent >= 0 ? this.themeAccent : undefined;
  }

  private activeAccentHex(): string {
    return this.color(this.activeAccentNum(), '#ff007aff');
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
    return formatArgb(value, fallback);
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
    if (snap.kind === 'path' || snap.kind === 'navBar' || snap.kind === 'tabBar' ||
      snap.kind === 'alert' || snap.kind === 'confirmationDialog' || snap.kind === 'sheet' ||
      snap.kind === 'searchField' || snap.kind === 'datePicker') {
      return '#00000000';
    }
    return this.color(snap.background, '#00000000');
  }

  private resolvedRadius(): number {
    return this.model.snapshot.radius;
  }

  private resolvedBorderWidth(): number {
    const snap = this.model.snapshot;
    if (snap.kind === 'path' || snap.kind === 'sheet') return 0;
    return snap.borderWidth;
  }

  private resolvedBorderColor(): string {
    const snap = this.model.snapshot;
    if (snap.kind === 'path' || snap.kind === 'sheet') return '#00000000';
    return this.color(snap.border, '#00000000');
  }

  private touchesSafeTop(): boolean {
    return !this.isDesktop && this.safeTop > 0 &&
      Math.abs(this.model.snapshot.y - this.safeTop) <= 2;
  }

  private touchesSafeBottom(): boolean {
    const absBottom = this.model.snapshot.y + this.model.snapshot.height + this.extraHeight;
    return !this.isDesktop && this.safeBottom > 0 && this.viewportHeight > 0 &&
      Math.abs(absBottom - (this.viewportHeight - this.safeBottom)) <= 2;
  }

  private safeTopExtension(): number {
    const k = this.model.snapshot.kind;
    if (!this.isDesktop && this.isNavigationScroll()) {
      return Math.max(0, this.model.snapshot.y - this.navigationOrigin);
    }
    if (k === 'tabContent' || k === 'navStack' || k === 'navBar' || k === 'scroll') {
      return this.touchesSafeTop() ? this.safeTop : 0;
    }
    return 0;
  }

  private safeBottomExtension(): number {
    const k = this.model.snapshot.kind;
    if (!this.isDesktop && (k === 'tabContent' || k === 'navStack' || this.isNavigationScroll())) {
      const inset = k === 'tabContent' ? (this.model.snapshot.doubleValue ?? 0) : this.tabBarInset;
      const bottom = this.model.snapshot.y + this.model.snapshot.height;
      if (inset > 0 && Math.abs(this.viewportHeight - this.safeBottom - bottom - inset) < 2) {
        return inset + this.safeBottom;
      }
    }
    if (k === 'tabBar' || k === 'bottomBar' || k === 'navStack' || k === 'scroll') {
      return this.touchesSafeBottom() ? this.safeBottom : 0;
    }
    return 0;
  }

  private resolveInputType(): InputType {
    const kb = this.model.snapshot.keyboardType;
    if (this.model.snapshot.secure) {
      if (kb === 'numberPad' || kb === 'asciiCapableNumberPad') {
        return InputType.NUMBER_PASSWORD;
      }
      return InputType.Password;
    }
    if (kb === 'numberPad' || kb === 'asciiCapableNumberPad') return InputType.Number;
    if (kb === 'decimalPad') return InputType.NUMBER_DECIMAL;
    if (kb === 'phonePad' || kb === 'namePhonePad') return InputType.PhoneNumber;
    if (kb === 'emailAddress') return InputType.Email;
    if (kb === 'url' || kb === 'webSearch') return InputType.URL;
    return InputType.Normal;
  }

  private resolveTextAreaType(): TextAreaType {
    const kb = this.model.snapshot.keyboardType;
    if (kb === 'numberPad' || kb === 'asciiCapableNumberPad') return TextAreaType.NUMBER;
    if (kb === 'decimalPad') return TextAreaType.NUMBER_DECIMAL;
    if (kb === 'phonePad' || kb === 'namePhonePad') return TextAreaType.PHONE_NUMBER;
    if (kb === 'emailAddress') return TextAreaType.EMAIL;
    if (kb === 'url' || kb === 'webSearch') return TextAreaType.URL;
    return TextAreaType.NORMAL;
  }

  private applyAutocapitalization(prev: string, next: string): string {
    const mode = this.model.snapshot.autocapitalization;
    if (!mode || mode === 'never' || next.length <= prev.length) return next;
    if (mode === 'characters') {
      return next.toUpperCase();
    }
    if (!next.startsWith(prev)) return next;
    const inserted = next.substring(prev.length);
    if (mode === 'words') {
      const capStart = prev.length === 0 || /\s$/.test(prev);
      let out = '';
      let capitalizeNext = capStart;
      for (let i = 0; i < inserted.length; i++) {
        const ch = inserted.charAt(i);
        if (capitalizeNext && /[a-z]/.test(ch)) {
          out += ch.toUpperCase();
          capitalizeNext = false;
        } else {
          out += ch;
          capitalizeNext = /\s/.test(ch);
        }
      }
      return prev + out;
    }
    if (mode === 'sentences') {
      const capStart = prev.length === 0 || /[.!?]\s+$/.test(prev);
      if (capStart && inserted.length > 0 && /[a-z]/.test(inserted.charAt(0))) {
        return prev + inserted.charAt(0).toUpperCase() + inserted.substring(1);
      }
    }
    return next;
  }

  private navSlots(kind: string): GalleryModel[] {
    return this.model.children.filter((child: GalleryModel) => child.snapshot.kind === kind);
  }

  @Builder
  private renderNavSlot(kind: string) {
    ForEach(this.navSlots(kind), (slot: GalleryModel) => {
      Stack({ alignContent: Alignment.TopStart }) {
        GalleryElement({
          model: slot,
          parentX: slot.snapshot.x,
          parentY: slot.snapshot.y,
          parentOpacity: this.model.snapshot.opacity
        })
      }
      .width(slot.snapshot.width)
      .height(slot.snapshot.height)
    }, (slot: GalleryModel) => String(slot.snapshot.id))
  }

  private resolvedNavTopInset(): number {
    return this.navTopInset > 0 ? this.navTopInset : (this.model.snapshot.kind === 'navBar' ? this.safeTopExtension() : 0);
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

  private titleInset(): number {
    const leading = this.navSlots('navBarLeading');
    const trailing = this.navSlots('navBarTrailing');
    const left = leading.length > 0 ? leading[0].snapshot.width : 0;
    const right = trailing.length > 0 ? trailing[0].snapshot.width : 0;
    return 16 + (Math.max(left, right) > 0 ? Math.max(left, right) + 8 : 0);
  }

  private scrollingTitleHeight(): number {
    return this.model.snapshot.styleName === 'navigationTitle' ? (this.model.snapshot.intValue ?? 0) : 0;
  }

  @Builder
  private largeTitle(height: number) {
    Row() {
      Text(this.model.snapshot.title ?? '')
        .fontSize(34)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.isAppDark() ? '#ffffffff' : '#ff000000')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height(height)
    .alignItems(VerticalAlign.Bottom)
    .padding({ left: 16, right: 16, bottom: 4 })
  }

  @Builder
  private renderNavBar() {
    // iOS 27 Liquid Glass navigation bar: inline or large title + leading/principal/trailing toolbar slots
    Column() {
      Stack() {
        Row({ space: 8 }) {
          this.renderNavSlot('navBarLeading')
          Blank()
          this.renderNavSlot('navBarTrailing')
        }
        .width('100%')
        .height('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 16, right: 16 })

        if (this.navSlots('navBarPrincipal').length > 0) {
          Row() {
            this.renderNavSlot('navBarPrincipal')
          }
          .constraintSize({ maxWidth: Math.max(0, this.model.snapshot.width - 2 * this.titleInset()) })
          .clip(true)
        } else if (this.model.snapshot.styleName !== 'large' &&
          (this.model.snapshot.styleName !== 'collapsible' || this.navigationTitleCollapsed) &&
          (this.model.snapshot.title ?? '').length > 0) {
          Text(this.model.snapshot.title ?? '')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.isAppDark() ? '#ffffffff' : '#ff000000')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: this.titleInset(), right: this.titleInset() })
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width('100%')
      .height(this.model.snapshot.styleName === 'large' ? '56vp' : '100%')

      if (this.model.snapshot.styleName === 'large' && (this.model.snapshot.title ?? '').length > 0) {
        this.largeTitle(this.model.snapshot.height - 56)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.resolvedNavTopInset() })
  }

  @Builder
  private renderWheelPicker() {
    Stack() {
      Row()
        .width('100%')
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.isNodeDark() ? '#1effffff' : '#0e000000')
        .hitTestBehavior(HitTestMode.None)
      TextPicker({
        range: this.model.snapshot.items ?? [],
        selected: this.model.snapshot.intValue ?? 0
      })
        .canLoop(false)
        .defaultPickerItemHeight(32)
        .divider(null)
        .selectedTextStyle({
          color: this.isNodeDark() ? '#ffffffff' : '#ff000000',
          font: { size: 21, weight: FontWeight.Normal }
        })
        .textStyle({
          color: this.isNodeDark() ? '#38ffffff' : '#30000000',
          font: { size: 18, weight: FontWeight.Normal }
        })
        .disappearTextStyle({
          color: this.isNodeDark() ? '#14ffffff' : '#10000000',
          font: { size: 16, weight: FontWeight.Normal }
        })
        .enabled(this.model.snapshot.enabled)
        .width('100%')
        .height('100%')
        .onChange((_value: string | string[], index: number | number[]) => {
          const idx = Array.isArray(index) ? (index.length > 0 ? index[0] : 0) : index;
          if (idx !== (this.model.snapshot.intValue ?? 0)) {
            this.emitEvent(this.model.snapshot.id, 12, String(idx));
          }
        })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private renderBottomBar() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.children()
    }
    .width('100%')
    .height('100%')
    .padding({ bottom: this.safeBottomExtension() })
  }

  @Builder
  private renderSwitch() {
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
        : (this.isAppDark() ? '#5c787880' : '#33787880'))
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
  }

  private isNodeDark(): boolean {
    return this.model.snapshot.dark ?? this.isDark;
  }

  private isBorderlessSemanticButton(): boolean {
    const style = this.model.snapshot.styleName ?? 'bordered';
    if (!this.isDesktop && style === 'automatic') return true;
    return style === 'borderless' || style === 'link' || style === 'plain';
  }

  private semanticButtonLabel(): string {
    const snap = this.model.snapshot;
    if (snap.label.length > 0) return snap.label;
    if (snap.title !== undefined && snap.title.length > 0) return snap.title;
    return snap.text;
  }

  private resolveButtonHorizontalPadding(): number {
    if (this.isBorderlessSemanticButton()) return 0;
    return 6;
  }

  private handleButtonTouch(event: TouchEvent): void {
    if (!this.model.snapshot.enabled || !this.model.snapshot.hitTesting) {
      if (this.buttonPressed) {
        this.buttonPressed = false;
        this.emitEvent(this.model.snapshot.id, 5, '');
      }
      return;
    }
    if (event.type === TouchType.Down) {
      if (!this.buttonPressed) {
        this.buttonPressed = true;
        this.action(4);
      }
    } else if (event.type === TouchType.Move) {
      if (this.buttonPressed && event.touches.length > 0) {
        const point = event.touches[0];
        if (point.x < 0 || point.y < 0 ||
          point.x > Number(event.target.area.width) ||
          point.y > Number(event.target.area.height)) {
          this.buttonPressed = false;
          this.action(5);
        }
      }
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      if (this.buttonPressed) {
        this.buttonPressed = false;
        this.action(5);
      }
    }
  }

  private trackPress(event: TouchEvent, part: number): void {
    if (this.isDesktop || !this.model.snapshot.enabled) return;
    if (event.type === TouchType.Down) this.pressedPart = part;
    if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.pressedPart = -1;
    if (event.type === TouchType.Move && this.pressedPart === part && event.touches.length > 0) {
      const point = event.touches[0];
      if (point.x < 0 || point.y < 0 || point.x > Number(event.target.area.width) ||
        point.y > Number(event.target.area.height)) this.pressedPart = -1;
    }
  }

  @Builder
  private renderSlider() {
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
        .backgroundColor(this.color(this.model.snapshot.tint, '#ff007aff'))
        .opacity(this.model.snapshot.enabled ? 1 : 0.35)
      Row()
        .width(36)
        .height(22)
        .opacity(this.model.snapshot.enabled ? 1 : 0)
        .borderRadius(11)
        .backgroundColor('#ffffffff')
        .border({ width: 0.6, color: '#14000000' })
        .shadow({ radius: 6, color: '#2b000000', offsetY: 2 })
        .scale({ x: this.pressedPart === 0 ? 1.09 : 1, y: this.pressedPart === 0 ? 1.09 : 1 })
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
      if (!this.model.snapshot.enabled) return;
      this.trackPress(event, 0);
      if (event.type === TouchType.Cancel) {
        this.emitEvent(this.model.snapshot.id, 20, String(this.model.snapshot.doubleValue ?? 0));
        return;
      }
      const point = event.changedTouches[0] ?? event.touches[0];
      if (!point) return;
      if (event.type === TouchType.Down || event.type === TouchType.Move || event.type === TouchType.Up) {
        const inset = this.isDesktop ? 0 : Math.min(18, this.model.snapshot.width / 2);
        const w = Math.max(1, this.model.snapshot.width - 2 * inset);
        const frac = Math.max(0, Math.min(1, (point.x - inset) / w));
        const minV = this.model.snapshot.minValue ?? 0;
        const maxV = this.model.snapshot.maxValue ?? 1;
        const val = minV + frac * (maxV - minV);
        // 11 is a move (gesture still open); 20 ends it, so one drag is one
        // undo step instead of one per sample.
        this.emitEvent(this.model.snapshot.id, event.type === TouchType.Up ? 20 : 11, String(val));
      }
    })
  }

  @Builder
  private renderSegmented() {
    Row() {
      ForEach(this.model.snapshot.items ?? [], (item: string, idx: number) => {
        Text(item)
          .fontSize(13)
          .fontWeight(idx === (this.model.snapshot.intValue ?? 0) ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(idx === (this.model.snapshot.intValue ?? 0)
            ? (this.isAppDark() ? '#ffffffff' : '#ff000000')
            : (this.isAppDark() ? '#ccffffff' : '#ff3c3c43'))
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .layoutWeight(1)
          .height('100%')
          .borderRadius(999)
          .backgroundColor(idx === (this.model.snapshot.intValue ?? 0)
            ? (this.isAppDark() ? '#ff636366' : '#ffffffff')
            : this.pressedPart === idx ? '#28787880' : '#00000000')
          .opacity(this.pressedPart === idx && idx === (this.model.snapshot.intValue ?? 0) ? 0.7 : 1)
          .onTouch((event: TouchEvent) => this.trackPress(event, idx))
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
    .backgroundColor(this.isAppDark() ? '#3d767680' : '#1f767680')
  }

  @Builder
  private renderStepper() {
    Row() {
      Row() {
        Text('−')
          .fontSize(20)
          .fontColor(this.isAppDark() ? '#ffffffff' : '#ff000000')
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .height('100%')
          .backgroundColor(this.pressedPart === 0 ? '#28787880' : '#00000000')
          .onTouch((event: TouchEvent) => this.trackPress(event, 0))
          .onClick(() => {
            if (this.model.snapshot.enabled) this.emitEvent(this.model.snapshot.id, 13, '-1');
          })
        Divider().vertical(true).height(18).color(this.isAppDark() ? '#33ffffff' : '#24000000')
        Text('+')
          .fontSize(20)
          .fontColor(this.isAppDark() ? '#ffffffff' : '#ff000000')
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .height('100%')
          .backgroundColor(this.pressedPart === 1 ? '#28787880' : '#00000000')
          .onTouch((event: TouchEvent) => this.trackPress(event, 1))
          .onClick(() => {
            if (this.model.snapshot.enabled) this.emitEvent(this.model.snapshot.id, 13, '1');
          })
      }
      .width(96)
      .height(34)
      .borderRadius(17)
      .clip(true)
      .backgroundColor(this.isAppDark() ? '#3d767680' : '#1f767680')
      .opacity(this.model.snapshot.enabled ? 1 : 0.4)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.End)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderSemanticButton() {
    Button({ type: this.isBorderlessSemanticButton() ? ButtonType.Normal : ButtonType.Capsule }) {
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
      .stateEffect(this.isDesktop)
      .accessibilityText(this.semanticButtonLabel())
      .accessibilitySelected(this.model.snapshot.selected)
      .id(this.semanticButtonLabel().length > 0
        ? 'swift-action-' + this.semanticButtonLabel()
        : 'swift-node-' + String(this.model.snapshot.id))
      .opacity(this.model.snapshot.enabled ? (this.pressedPart === 0 ? 0.8 : 1) : 0.45)
      .scale({ x: this.pressedPart === 0 ? 0.96 : 1, y: this.pressedPart === 0 ? 0.96 : 1 })
      .onTouch((event: TouchEvent) => this.trackPress(event, 0))
      .onClick(() => this.action(1))
  }

  private resolveButtonBg(): string {
    const snap = this.model.snapshot;
    const isDestructive = snap.subtitle === 'destructive';
    const style = snap.styleName ?? 'bordered';
    const accentNum = this.activeAccentNum();
    const accent = isDestructive
      ? '#ffff3b30'
      : this.color(accentNum, '#ff007aff');
    if (style === 'borderedProminent' || style === 'filled') {
      return snap.enabled ? accent : (this.isAppDark() ? '#3d767680' : '#1f767680');
    }
    if (this.isBorderlessSemanticButton()) return '#00000000';
    return this.isAppDark() ? '#3d767680' : '#1f767680';
  }

  private resolveButtonFg(): string {
    const snap = this.model.snapshot;
    const isDestructive = snap.subtitle === 'destructive';
    const style = snap.styleName ?? 'bordered';
    const accentNum = this.activeAccentNum();
    if (style === 'borderedProminent' || style === 'filled') {
      if (!snap.enabled) return this.isAppDark() ? '#99ebebf5' : '#993c3c43';
      if (isDestructive) return '#ffffffff';
      return onAccentInk(accentNum);
    }
    if (!snap.enabled) return this.isAppDark() ? '#99ebebf5' : '#993c3c43';
    if (isDestructive) return '#ffff3b30';
    return this.color(accentNum, '#ff007aff');
  }

  private tabIconAt(idx: number): string {
    const icons = this.model.snapshot.itemIcons;
    if (icons && idx >= 0 && idx < icons.length && icons[idx].length > 0) {
      return icons[idx];
    }
    return '';
  }

  private tabActiveFillHex(): string {
    return this.isAppDark() ? '#66000000' : '#13000000';
  }

  private tabVectorAt(idx: number): TabIconVector | undefined {
    const vecs = this.model.snapshot.itemIconVectors;
    if (vecs && idx >= 0 && idx < vecs.length) {
      const v = vecs[idx];
      if (hasValidTabVector(v)) {
        return v as TabIconVector;
      }
    }
    return undefined;
  }

  private tabVectorLayersAt(idx: number): TabIconVectorLayer[] {
    const v = this.tabVectorAt(idx);
    return v && v.layers ? v.layers : [];
  }

  // A floating bar can use the clear space above the gesture indicator.
  // Keep the full inset for taller system navigation bars.
  private tabBarDrop(): number {
    const inset = this.safeBottomExtension();
    return inset <= 34 ? Math.min(12, Math.max(0, inset - 16)) : 0;
  }

  @Builder
  private renderTabBar() {
    Row() {
      Row() {
        ForEach(this.model.snapshot.items ?? [], (label: string, idx: number) => {
          Column({ space: 4 }) {
            if (this.tabVectorAt(idx) !== undefined) {
              Stack() {
                ForEach(this.tabVectorLayersAt(idx), (layer: TabIconVectorLayer, layerIdx: number) => {
                  if (isTabVectorLayerStroked(layer)) {
                    Path()
                      .commands(tabVectorLayerCommandsPx(this.tabVectorAt(idx) as TabIconVector, layer, 22, this.pxScale))
                      .width(22)
                      .height(22)
                      .fill('#00000000')
                      .stroke(idx === (this.model.snapshot.intValue ?? 0)
                        ? this.activeAccentHex()
                        : (this.isAppDark() ? '#ffffffff' : '#ff000000'))
                      .strokeWidth(tabVectorLayerStrokeWidthVp(this.tabVectorAt(idx) as TabIconVector, layer, 22))
                      .strokeLineCap(LineCapStyle.Round)
                      .strokeLineJoin(LineJoinStyle.Round)
                      .antiAlias(true)
                      .hitTestBehavior(HitTestMode.None)
                  } else {
                    Path()
                      .commands(tabVectorLayerCommandsPx(this.tabVectorAt(idx) as TabIconVector, layer, 22, this.pxScale))
                      .width(22)
                      .height(22)
                      .fill(idx === (this.model.snapshot.intValue ?? 0)
                        ? this.activeAccentHex()
                        : (this.isAppDark() ? '#ffffffff' : '#ff000000'))
                      .stroke('#00000000')
                      .antiAlias(true)
                      .hitTestBehavior(HitTestMode.None)
                  }
                }, (_layer: TabIconVectorLayer, layerIdx: number) => `${idx}_${layerIdx}`)
              }
              .width(22)
              .height(22)
              .hitTestBehavior(HitTestMode.None)
            } else if (this.tabIconAt(idx).length > 0) {
              Path().commands(scaleSvgPathToPx(tabIconSvg24(this.tabIconAt(idx)), (22 / 24) * this.pxScale))
                .width(22)
                .height(22)
                .fill(idx === (this.model.snapshot.intValue ?? 0) ? this.tabActiveFillHex() : '#00000000')
                .stroke(idx === (this.model.snapshot.intValue ?? 0)
                  ? this.activeAccentHex()
                  : (this.isAppDark() ? '#ffffffff' : '#ff000000'))
                .strokeWidth(idx === (this.model.snapshot.intValue ?? 0) ? 2.0 : 1.7)
                .strokeLineCap(LineCapStyle.Round)
                .strokeLineJoin(LineJoinStyle.Round)
                .antiAlias(true)
                .hitTestBehavior(HitTestMode.None)
            }
            Text(label)
              .fontSize((this.tabVectorAt(idx) !== undefined || this.tabIconAt(idx).length > 0) ? 11 : 13)
              .fontWeight(idx === (this.model.snapshot.intValue ?? 0) ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(idx === (this.model.snapshot.intValue ?? 0)
                ? this.activeAccentHex()
                : (this.isAppDark() ? '#ffffffff' : '#ff000000'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .borderRadius(999)
          .backgroundColor(idx === (this.model.snapshot.intValue ?? 0) ? this.tabActiveFillHex() : '#00000000')
          .animation({ duration: 180, curve: Curve.EaseOut })
          .onClick(() => this.emitEvent(this.model.snapshot.id, 12, String(idx)))
        }, (label: string, idx: number) => `${idx}_${label}`)
      }
      .width('100%')
      .height(60)
      .padding(4)
      .borderRadius(30)
      .backgroundColor(this.isDesktop ? (this.isAppDark() ? '#e61c1c20' : '#ecffffff')
        : (this.isAppDark() ? '#b0242427' : '#a8ffffff'))
      .backgroundEffect(this.isDesktop ? undefined : {
        radius: 12 * this.pxScale, saturation: 1.35, brightness: 1,
        color: '#00000000', policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
      })
      .borderWidth(0.8)
      .borderColor(this.isDesktop ? (this.isAppDark() ? '#28ffffff' : '#ccffffff') : {
        top: this.isAppDark() ? '#5cffffff' : '#f2ffffff', bottom: this.isAppDark() ? '#33ffffff' : '#99ffffff',
        left: this.isAppDark() ? '#24ffffff' : '#55ffffff', right: this.isAppDark() ? '#24ffffff' : '#55ffffff'
      })
      .shadow({ radius: 14, color: '#26000000', offsetY: 4 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16,
      top: 6 + this.tabBarDrop(), bottom: 6 + this.safeBottomExtension() - this.tabBarDrop() })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderMenuPicker() {
    Row({ space: 4 }) {
      Text(this.model.snapshot.title ?? '')
        .fontSize(17)
        .fontColor(this.model.snapshot.enabled ? this.activeAccentHex() : (this.isNodeDark() ? '#99ebebf5' : '#993c3c43'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
      Path()
        .commands(scaleSvgPathToPx('M1 6 L5 2 L9 6 M1 10 L5 14 L9 10', this.pxScale))
        .width(10)
        .height(16)
        .fill('#00000000')
        .stroke(this.model.snapshot.enabled ? this.activeAccentHex() : (this.isNodeDark() ? '#99ebebf5' : '#993c3c43'))
        .strokeWidth(1.6)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
    }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .enabled(this.model.snapshot.enabled)
      .bindMenu((this.model.snapshot.items ?? []).map((label: string, idx: number): MenuElement => ({
        value: idx === (this.model.snapshot.intValue ?? 0) ? '✓ ' + label : label,
        action: () => this.emitEvent(this.model.snapshot.id, 12, String(idx))
      })))
  }

  private resolvedSearchText(): string {
    if (this.model.snapshot.text.length > 0) return this.model.snapshot.text;
    return this.model.snapshot.subtitle ?? '';
  }

  private resolvedSearchPlaceholder(): string {
    if (this.model.snapshot.placeholder.length > 0) return this.model.snapshot.placeholder;
    if ((this.model.snapshot.title ?? '').length > 0) return this.model.snapshot.title as string;
    return 'Search';
  }

  @Builder
  private renderSearchField() {
    Row({ space: 8 }) {
      Search({
        value: this.resolvedSearchText(),
        placeholder: this.resolvedSearchPlaceholder()
      })
        .layoutWeight(1)
        .height('100%')
        .margin(0)
        .backgroundColor(this.model.snapshot.styleName === 'toolbar'
          ? (this.isNodeDark() ? '#28ffffff' : '#16767680')
          : this.isPinnedDrawer() && this.isDesktop ? (this.isNodeDark() ? '#f5252527' : '#f5fafafc')
          : this.isPinnedDrawer() ? (this.isNodeDark() ? '#cd252527' : '#c4fafafc')
          : (this.isNodeDark() ? '#24ffffff' : '#88ffffff'))
        .fontColor(this.color(this.model.snapshot.foreground, this.isNodeDark() ? '#f2ffffff' : '#ff182431'))
        .backdropBlur(!this.isDesktop && this.isPinnedDrawer() ? 12 * this.pxScale : 0)
        .shadow(!this.isDesktop && this.isPinnedDrawer() ? { radius: 8, color: '#14000000', offsetY: 3 } : undefined)
        .placeholderColor(this.isNodeDark() ? '#80ffffff' : '#73000000')
        .placeholderFont({ size: this.model.snapshot.styleName === 'toolbar' ? 14 : 17, weight: FontWeight.Normal })
        .textFont({ size: this.model.snapshot.styleName === 'toolbar' ? 14 : 17, weight: FontWeight.Normal })
        .searchIcon({ size: 16, color: this.isNodeDark() ? '#99ffffff' : '#80000000' })
        .cancelButton({
          style: CancelButtonStyle.INPUT,
          icon: { size: 16, color: this.isNodeDark() ? '#99ffffff' : '#80000000' }
        })
        .caretStyle({ color: this.activeAccentHex() })
        .enabled(this.model.snapshot.enabled)
        .onEditChange((isEditing: boolean) => {
          this.action(isEditing ? 8 : 9);
          if (isEditing && !(this.model.snapshot.boolValue ?? false)) {
            this.emitEvent(this.model.snapshot.id, 10, '1');
          }
        })
        .onSubmit((_value: string) => this.emitEvent(this.model.snapshot.id, 16, ''))
        .onChange((value: string) => {
          const normalized = this.applyAutocapitalization(this.resolvedSearchText(), value);
          if (normalized !== this.resolvedSearchText()) {
            this.emitEvent(this.model.snapshot.id, 7, normalized);
          }
        })

      if ((this.model.snapshot.boolValue ?? false) && this.model.snapshot.styleName !== 'sidebar') {
        Text('Cancel')
          .fontSize(15)
          .fontColor(this.activeAccentHex())
          .onClick(() => {
            this.emitEvent(this.model.snapshot.id, 10, '0');
          })
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(VerticalAlign.Center)
  }

  // Swift Foundation and ArkTS can run with different local time zones.
  // Present the same wall time as Swift and undo the shift when committing.
  private pickerDate(): Date {
    const snap = this.model.snapshot;
    const date = dateFromEpochSec(snap.doubleValue);
    if (snap.dateOffsetSeconds !== undefined) {
      date.setTime(date.getTime() + (snap.dateOffsetSeconds + date.getTimezoneOffset() * 60) * 1000);
    }
    return date;
  }

  private commitPickerDate(date: Date): void {
    const snap = this.model.snapshot;
    const shift = snap.dateOffsetSeconds === undefined ? 0 : snap.dateOffsetSeconds + date.getTimezoneOffset() * 60;
    this.emitEvent(snap.id, 20, String(date.getTime() / 1000 - shift));
  }

  private pickerLabel(time: boolean): string {
    const date = this.pickerDate();
    if (time) return String(date.getHours()).padStart(2, '0') + ':' + String(date.getMinutes()).padStart(2, '0');
    return date.toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
  }

  private openNativeDateOrTimeDialog(time: boolean): void {
    const snap = this.model.snapshot;
    const current = this.pickerDate();
    const accent = this.activeAccentHex();
    const bgHex = this.isAppDark() ? '#ff242428' : '#ffffffff';
    const textHex = this.isAppDark() ? '#e6ffffff' : '#ff182431';
    const dimHex = this.isAppDark() ? '#66ffffff' : '#66182431';
    if (time) {
      this.getUIContext().showTimePickerDialog({
        selected: current,
        useMilitaryTime: true,
        backgroundColor: bgHex,
        selectedTextStyle: { color: accent, font: { size: 20, weight: FontWeight.Bold } },
        textStyle: { color: textHex, font: { size: 16 } },
        disappearTextStyle: { color: dimHex, font: { size: 14 } },
        acceptButtonStyle: { fontColor: accent },
        cancelButtonStyle: { fontColor: this.isAppDark() ? '#ccffffff' : '#99000000' },
        onAccept: (res: TimePickerResult) => {
          const next = new Date(current.getTime());
          next.setHours(res.hour, res.minute, 0, 0);
          this.commitPickerDate(next);
        }
      });
    } else {
      this.getUIContext().showDatePickerDialog({
        start: datePickerStartDate(snap.minValue, snap.maxValue),
        end: datePickerEndDate(snap.minValue, snap.maxValue),
        selected: current,
        showTime: false,
        useMilitaryTime: true,
        backgroundColor: bgHex,
        selectedTextStyle: { color: accent, font: { size: 20, weight: FontWeight.Bold } },
        textStyle: { color: textHex, font: { size: 16 } },
        disappearTextStyle: { color: dimHex, font: { size: 14 } },
        acceptButtonStyle: { fontColor: accent },
        cancelButtonStyle: { fontColor: this.isAppDark() ? '#ccffffff' : '#99000000' },
        onDateAccept: (val: Date) => {
          val.setHours(current.getHours(), current.getMinutes(), 0, 0);
          this.commitPickerDate(val);
        }
      });
    }
  }

  @Builder
  private renderDatePicker() {
    if (this.model.snapshot.styleName === 'graphical' || this.model.snapshot.styleName === 'wheel' ||
      this.model.snapshot.height >= 120) {
      if ((this.model.snapshot.subtitle ?? 'dateAndTime') === 'hourAndMinute') {
        TimePicker({ selected: this.pickerDate() })
          .useMilitaryTime(true)
          .selectedTextStyle({ color: this.activeAccentHex(), font: { size: 18, weight: FontWeight.Bold } })
          .textStyle({ color: this.isAppDark() ? '#ccffffff' : '#ff182431', font: { size: 15 } })
          .disappearTextStyle({ color: this.isAppDark() ? '#66ffffff' : '#66182431', font: { size: 13 } })
          .enabled(this.model.snapshot.enabled)
          .width('100%')
          .height('100%')
          .onChange((res: TimePickerResult) => {
            const next = this.pickerDate();
            next.setHours(res.hour, res.minute, 0, 0);
            this.commitPickerDate(next);
          })
      } else {
        DatePicker({
          start: datePickerStartDate(this.model.snapshot.minValue, this.model.snapshot.maxValue),
          end: datePickerEndDate(this.model.snapshot.minValue, this.model.snapshot.maxValue),
          selected: this.pickerDate()
        })
          .selectedTextStyle({ color: this.activeAccentHex(), font: { size: 18, weight: FontWeight.Bold } })
          .textStyle({ color: this.isAppDark() ? '#ccffffff' : '#ff182431', font: { size: 15 } })
          .disappearTextStyle({ color: this.isAppDark() ? '#66ffffff' : '#66182431', font: { size: 13 } })
          .enabled(this.model.snapshot.enabled)
          .width('100%')
          .height('100%')
          .onDateChange((val: Date) => {
            this.commitPickerDate(val);
          })
      }
    } else {
      Row({ space: 4 }) {
        if (this.model.snapshot.subtitle !== 'hourAndMinute') {
          this.pickerChip(false)
        }
        if (this.model.snapshot.subtitle !== 'date') {
          this.pickerChip(true)
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
    }
  }

  @Builder
  private pickerChip(time: boolean) {
    Button(this.pickerLabel(time), { type: ButtonType.Capsule })
      .height(34)
      .padding({ left: 9, right: 9 })
      .fontSize(16)
      .fontWeight(FontWeight.Normal)
      .fontColor(this.isNodeDark() ? '#ffffffff' : '#ff000000')
      .backgroundColor(!this.model.snapshot.enabled ? '#00000000' : (this.isNodeDark() ? '#3d767680' : '#1f767680'))
      .stateEffect(this.model.snapshot.enabled)
      .onClick(() => {
        if (this.model.snapshot.enabled) this.openNativeDateOrTimeDialog(time);
      })
  }

  private stackAlertActions(): boolean {
    const actions = this.model.snapshot.alertActions ?? [];
    return this.model.snapshot.kind === 'confirmationDialog' || actions.length > 2 ||
      actions.some((action: AlertActionNode) => action.title.length > 14);
  }

  private alertIndices(): number[] {
    const actions = this.model.snapshot.alertActions ?? [];
    const indices = actions.map((action: AlertActionNode, index: number) => index);
    if (!this.stackAlertActions() && actions.length === 2 && actions[1].role === 'cancel') {
      indices.reverse();
    }
    return indices;
  }

  @Builder
  private alertButton(act: AlertActionNode, index: number) {
    Button(act.title, { type: ButtonType.Capsule })
      .height(44)
      .width(this.stackAlertActions() ? '100%' : undefined)
      .layoutWeight(this.stackAlertActions() ? 0 : 1)
      .fontSize(16)
      .fontWeight(FontWeight.Medium)
      .fontColor(act.role === 'destructive' ? '#ffff3b30' : '#ff007aff')
      .backgroundColor(this.isAppDark() ? '#1fffffff' : '#14000000')
      .enabled(act.enabled)
      .onClick(() => this.emitEvent(this.model.snapshot.id, 12, String(index)))
  }

  @Builder
  private renderAlert() {
    Column({ space: this.stackAlertActions() ? 5 : 12 }) {
      if ((this.model.snapshot.title ?? '').length > 0) {
        Text(this.model.snapshot.title ?? '')
          .textAlign(this.model.snapshot.kind === 'confirmationDialog' ? TextAlign.Center : TextAlign.Start)
          .fontSize(17)
          .fontWeight(this.model.snapshot.kind === 'confirmationDialog' ? FontWeight.Medium : FontWeight.Bold)
          .fontColor(this.isAppDark() ? '#ffffffff' : '#ff000000')
          .width('100%')
      }
      if ((this.model.snapshot.subtitle ?? '').length > 0) {
        Text(this.model.snapshot.subtitle ?? '')
          .fontSize(14)
          .fontColor(this.isAppDark() ? '#ccebebf5' : '#b83c3c43')
          .width('100%')
      }
      if (this.stackAlertActions()) {
        Scroll() {
          Column({ space: 5 }) {
            ForEach(this.model.snapshot.alertActions ?? [], (act: AlertActionNode, idx: number) => {
              this.alertButton(act, idx)
            }, (act: AlertActionNode, idx: number) => `${idx}_${act.title}`)
          }
          .width('100%')
        }
        .width('100%')
        .layoutWeight(1)
      } else {
        Row({ space: 10 }) {
          ForEach(this.alertIndices(), (idx: number) => {
            this.alertButton(this.model.snapshot.alertActions![idx], idx)
          }, (idx: number) => String(idx))
        }
        .width('100%')
      }
    }
    .width('100%')
    .height(this.stackAlertActions() ? '100%' : undefined)
    .padding(this.model.snapshot.kind === 'confirmationDialog' ? 16 : (this.stackAlertActions() ? 12 : 20))
    .borderRadius(28)
    .backgroundColor(this.isDesktop ? (this.isAppDark() ? '#f2242428' : '#f5f7f7fa')
      : (this.isAppDark() ? '#d9242428' : '#def7f7fa'))
    .backdropBlur(this.isDesktop ? 0 : 26)
    .border({ width: 0.8, color: this.isAppDark() ? '#33ffffff' : '#ccffffff' })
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
      NavStackHost({ model: this.model, topSafeExt: this.safeTopExtension() })
    } else if (this.model.snapshot.kind === 'navBar') {
      this.renderNavBar()
    } else if (this.model.snapshot.kind === 'bottomBar') {
      this.renderBottomBar()
    } else if (this.model.snapshot.kind === 'sheet') {
      SheetPanel({
        model: this.model,
        dark: this.isAppDark(),
        emitEvent: (id: number, event: number, text: string) => this.emitEvent(id, event, text)
      })
    } else if (this.model.snapshot.kind === 'tabContent') {
      ForEach([this.model.snapshot.intValue ?? 0], (index: number) => {
        TabPage({ model: this.model, topSafeExt: this.safeTopExtension(),
          tabBarInset: this.model.snapshot.doubleValue ?? 0, positions: this.model.positionsForTab(index) })
      }, (index: number) => String(index))
    } else if (this.model.snapshot.kind === 'tabBar') {
      this.renderTabBar()
    } else if (this.model.snapshot.kind === 'alert' || this.model.snapshot.kind === 'confirmationDialog') {
      this.renderAlert()
    } else if (this.model.snapshot.kind === 'searchField') {
      this.renderSearchField()
    } else if (this.model.snapshot.kind === 'datePicker') {
      this.renderDatePicker()
    } else if (this.model.snapshot.kind === 'switch') {
      this.renderSwitch()
    } else if (this.model.snapshot.kind === 'slider') {
      this.renderSlider()
    } else if (this.model.snapshot.kind === 'segmented') {
      this.renderSegmented()
    } else if (this.model.snapshot.kind === 'wheelPicker') {
      this.renderWheelPicker()
    } else if (this.model.snapshot.kind === 'stepper') {
      this.renderStepper()
    } else if (this.model.snapshot.kind === 'semanticButton') {
      this.renderSemanticButton()
    } else if (this.model.snapshot.kind === 'nativeSurface') {
      this.renderNativeSurface()
    } else if (this.model.snapshot.kind === 'divider') {
      Divider().color(this.isAppDark() ? '#28ffffff' : '#1e3c3c43').strokeWidth(0.5)
    } else if (this.model.snapshot.kind === 'checkbox') {
      Toggle({ type: ToggleType.Checkbox, isOn: this.model.snapshot.boolValue ?? false })
        .selectedColor(this.color(this.model.snapshot.tint, '#ff007aff'))
        .enabled(this.model.snapshot.enabled)
        .onChange((isOn: boolean) => {
          if (isOn !== (this.model.snapshot.boolValue ?? false)) {
            this.emitEvent(this.model.snapshot.id, 10, isOn ? '1' : '0');
          }
        })
    } else if (this.model.snapshot.kind === 'menu') {
      this.renderMenuPicker()
    } else if (this.model.snapshot.kind === 'progressLinear') {
      Progress({ value: (this.model.snapshot.doubleValue ?? 0) * 100, total: 100, type: ProgressType.Linear })
        .color(this.color(this.model.snapshot.tint, '#ff007aff'))
        .width('100%')
    } else if (this.model.snapshot.kind === 'progressCircular') {
      LoadingProgress()
        .color(this.color(this.model.snapshot.tint, this.isAppDark() ? '#ffebebf5' : '#ff3c3c43'))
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
      Path().commands(scaleSvgPathToPx(this.model.snapshot.path, this.pxScale))
        .width('100%')
        .height('100%')
        .fill(this.color(this.model.snapshot.background, '#00000000'))
        .stroke(this.color(this.model.snapshot.border, '#00000000'))
        .strokeWidth(this.model.snapshot.borderWidth)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
        .strokeDashArray(this.model.snapshot.dash)
        .antiAlias(true)
        .hitTestBehavior(HitTestMode.None)
    } else if (this.model.snapshot.kind === 'editor') {
      if (this.model.snapshot.multiline) {
        TextArea({ text: this.model.snapshot.text, placeholder: this.model.snapshot.placeholder })
          .type(this.resolveTextAreaType())
          .onSubmit(() => this.emitEvent(this.model.snapshot.id, 16, ''))
          .backgroundColor(this.model.snapshot.plainTextField ? Color.Transparent
            : (this.isDesktop ? (this.isNodeDark() ? '#14ffffff' : '#ffffffff') : Color.Transparent))
          .padding(this.model.snapshot.plainTextField ? 0
            : (this.isDesktop ? { left: 8, right: 8, top: 6, bottom: 6 } : { left: 6, right: 6, top: 5, bottom: 5 }))
          .borderRadius(this.model.snapshot.plainTextField ? 0 : 6)
          .border(!this.model.snapshot.plainTextField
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
          .id('swift-editor-' + String(this.model.snapshot.id))
          .enterKeyType(this.editorEnterKey())
          .onAppear(() => this.syncControlState())
          .onFocus(() => { this.editorFocused = true; this.action(8); })
          .onBlur(() => { this.editorFocused = false; this.action(9); })
          .onChange((value: string) => {
            const normalized = this.applyAutocapitalization(this.model.snapshot.text, value);
            if (normalized !== this.model.snapshot.text) this.emitEvent(this.model.snapshot.id, 7, normalized);
          })
      } else {
        TextInput({ text: this.model.snapshot.text, placeholder: this.model.snapshot.placeholder })
          .type(this.resolveInputType())
          .showPasswordIcon(this.isDesktop)
          .backgroundColor(this.model.snapshot.plainTextField ? Color.Transparent
            : (this.isDesktop ? (this.isNodeDark() ? '#14ffffff' : '#ffffffff') : Color.Transparent))
          .padding(this.model.snapshot.plainTextField ? 0
            : (this.isDesktop ? { left: 8, right: 8, top: 0, bottom: 0 } : { left: 6, right: 6, top: 0, bottom: 0 }))
          .borderRadius(this.model.snapshot.plainTextField ? 0 : 6)
          .border(!this.model.snapshot.plainTextField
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
          .id('swift-editor-' + String(this.model.snapshot.id))
          .enterKeyType(this.editorEnterKey())
          .onAppear(() => this.syncControlState())
          .onFocus(() => { this.editorFocused = true; this.action(8); })
          .onBlur(() => { this.editorFocused = false; this.action(9); })
          .onChange((value: string) => {
            const normalized = this.applyAutocapitalization(this.model.snapshot.text, value);
            if (normalized !== this.model.snapshot.text) this.emitEvent(this.model.snapshot.id, 7, normalized);
          })
      }
    } else if (this.model.snapshot.kind === 'scroll') {
      Scroll(this.scroller) {
        Stack({ alignContent: Alignment.TopStart }) {
          // Keep the title inset in the stack geometry even when only the inline title is visible.
          if (this.scrollingTitleHeight() > 0 && !this.navigationTitleCollapsed) {
            Column() {
              this.largeTitle(this.scrollingTitleHeight())
            }
            .width('100%')
            .position({ x: 0, y: this.titleOrigin() })
          }
          ForEach(this.model.children, (child: GalleryModel) => {
            GalleryElement({
              model: child,
              parentX: this.model.snapshot.x,
              parentY: this.model.snapshot.y - this.safeTopExtension() - this.scrollingTitleHeight(),
              parentOpacity: this.model.snapshot.opacity
            })
          }, (child: GalleryModel) => String(child.snapshot.id))
        }
        .width(this.model.children.length > 0 ? this.model.children[0].snapshot.width : this.model.snapshot.width)
        .height(this.scrollContentHeight()
          + this.safeTopExtension() + this.safeBottomExtension() + this.scrollingTitleHeight())
      }
      .align(Alignment.TopStart)
      .width('100%')
      .height('100%')
      .scrollable(this.model.snapshot.scrollDirection === 'both' ? ScrollDirection.FREE :
        this.model.snapshot.scrollDirection === 'horizontal' ? ScrollDirection.Horizontal : ScrollDirection.Vertical)
      .linearGradientBlur(this.isNavigationScroll() ? 12 : 0, this.edgeBlur())
      .initialOffset({ xOffset: 0, yOffset: this.savedOffset() })
      .onAreaChange(() => this.updateScrollPosition())
      .onWillScroll((x: number, y: number, state: ScrollState) => {
        const dismissMode = this.model.snapshot.scrollDismissesKeyboard;
        if (state === ScrollState.Scroll &&
          (dismissMode === 'immediately' || dismissMode === 'interactively') &&
          (Math.abs(x) > 0.5 || Math.abs(y) > 0.5)) {
          try {
            this.getUIContext().getFocusController().clearFocus();
            inputMethod.getController().stopInputSession().catch(() => {});
          } catch (_err) {
          }
        }
        if (this.sheetDrag?.enabled && this.model.snapshot.scrollDirection !== 'horizontal') {
          return this.sheetDrag.consume(x, y, state, this.scroller.currentOffset().yOffset);
        }
        return { xOffset: x, yOffset: y };
      })
      .onDidScroll(() => this.updateScrollPosition())
      .edgeEffect(EdgeEffect.Spring)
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
      .focusable(this.model.snapshot.enabled)
      .accessibilityText(this.model.snapshot.label)
      .accessibilitySelected(this.model.snapshot.selected)
      .id(this.model.snapshot.label.length > 0 ? 'swift-action-' + this.model.snapshot.label : 'swift-node-' + String(this.model.snapshot.id))
      .onClick(() => this.action(1))
      .onHover((hovered: boolean) => this.action(hovered ? 2 : 3))
      .onTouch((event: TouchEvent) => this.handleButtonTouch(event))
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
        if (!this.model.snapshot.hitTesting || !this.model.snapshot.enabled) return;
        if (event.type === TouchType.Cancel && !this.pinchActive) {
          this.emitEvent(this.model.snapshot.id, 22, 'cancel');
          return;
        }
        if (this.model.snapshot.magnifiable && event.touches.length >= 2) {
          const t0 = event.touches[0];
          const t1 = event.touches[1];
          const dx = t1.x - t0.x;
          const dy = t1.y - t0.y;
          const span = Math.max(1, Math.hypot(dx, dy));
          const cx = this.model.snapshot.x + (t0.x + t1.x) * 0.5;
          const cy = this.model.snapshot.y + (t0.y + t1.y) * 0.5;
          const nowMs = Date.now();
          this.pinchCenterX = cx;
          this.pinchCenterY = cy;
          if (!this.pinchActive) {
            this.pinchActive = true;
            this.pinchInitialSpan = span;
            this.pinchLastScale = 1.0;
            this.pinchLastTimeMs = nowMs;
            this.emitEvent(this.model.snapshot.id, 21, `0|1|0|${cx}|${cy}`);
          } else if (event.type === TouchType.Cancel) {
            this.pinchActive = false;
            this.emitEvent(this.model.snapshot.id, 21, `3|${this.pinchLastScale}|0|${cx}|${cy}`);
          } else if (event.type === TouchType.Up && event.touches.length <= 2) {
            this.pinchActive = false;
            this.emitEvent(this.model.snapshot.id, 21, `2|${this.pinchLastScale}|0|${cx}|${cy}`);
          } else {
            const scale = Math.max(0.01, span / this.pinchInitialSpan);
            const dtSec = Math.max(1, nowMs - this.pinchLastTimeMs) / 1000.0;
            const velocity = (scale - this.pinchLastScale) / dtSec;
            this.pinchLastScale = scale;
            this.pinchLastTimeMs = nowMs;
            this.emitEvent(this.model.snapshot.id, 21, `1|${scale}|${velocity}|${cx}|${cy}`);
          }
          return;
        }
        if (this.pinchActive) {
          this.pinchActive = false;
          const endPhase = event.type === TouchType.Cancel ? 3 : 2;
          this.emitEvent(
            this.model.snapshot.id,
            21,
            `${endPhase}|${this.pinchLastScale}|0|${this.pinchCenterX}|${this.pinchCenterY}`
          );
          return;
        }
        if (event.touches.length === 0 && event.changedTouches.length === 0) return;
        const touch = event.touches.length > 0 ? event.touches[0] : event.changedTouches[0];
        const pointX = this.model.snapshot.x + touch.x;
        const pointY = this.model.snapshot.y + touch.y;
        const phase = event.type === TouchType.Down ? 2
          : event.type === TouchType.Up ? 3 : 1;
        this.emitEvent(this.model.snapshot.id, 22, `${phase}|${pointX}|${pointY}`);
      })
    } else {
      this.content()
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.visual()
      if (this.isNavigationScroll()) {
        this.scrollEdges()
      }
    }
    .zIndex(this.chromeLayer())
    .width(this.model.snapshot.width)
    .height(this.model.snapshot.height + this.extraHeight + this.safeTopExtension() + this.safeBottomExtension())
    .position({
      x: this.model.snapshot.x - this.parentX,
      y: this.model.snapshot.y - this.parentY - this.safeTopExtension() + this.yShift + (this.isPinnedDrawer() ? this.drawerShift : 0)
    })
    .backgroundColor(this.resolvedBackground())
    .border({
      width: this.resolvedBorderWidth(),
      radius: this.resolvedRadius(),
      color: this.resolvedBorderColor()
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

// Scope the inline title to a single retained destination, just like the scroller.
@Component
struct NavigationPage {
  @Consume('backLeaving') leaving: string;
  @Consume('backTravel') travel: number;
  @Prop destinationBg: string = '#00000000';
  @Provide({ allowOverride: 'navigationKey' }) navigationKey: string = '0';
  @ObjectLink model: GalleryModel;
  @Prop parentX: number;
  @Prop @Watch('syncOrigin') parentY: number;
  @Provide({ allowOverride: 'navigationOrigin' }) navigationOrigin: number = 0;
  @Prop parentOpacity: number;
  @Provide({ allowOverride: 'drawerShift' }) drawerShift: number = 0;
  @Provide({ allowOverride: 'navigationTitleCollapsed' }) navigationTitleCollapsed: boolean = false;

  aboutToAppear(): void {
    this.syncOrigin();
  }

  private shift(x: number, leaving: string, key: string): number {
    return leaving === key ? x : (leaving ? (x - this.model.snapshot.width) / 3 : 0);
  }

  private syncOrigin(): void {
    this.navigationOrigin = this.parentY;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      GalleryElement({
        model: this.model,
        parentX: this.parentX,
        parentY: this.parentY,
        parentOpacity: this.parentOpacity
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.destinationBg)
    .translate({ x: this.shift(this.travel, this.leaving, this.navigationKey) })
  }
}

@Component
struct NavStackHost {
  @ObjectLink @Watch('scheduleSync') model: GalleryModel;
  @Prop topSafeExt: number = 0;
  @Consume('surfaceId') surfaceId: number;
  @Consume('themeDark') themeDark: boolean;
  @Consume('themeSurfaceBg') themeSurfaceBg: number;
  @State private rootModel: GalleryModel | undefined = undefined;
  private pageInfos: NavPathStack = new NavPathStack();
  private pageCache: Map<string, GalleryModel> = new Map<string, GalleryModel>();

  @Consume('isDesktop') isDesktop: boolean;
  @Provide({ allowOverride: 'backLeaving' }) leaving: string = '';
  @Provide({ allowOverride: 'backTravel' }) travel: number = 0;
  private swipeProxy?: NavigationTransitionProxy;
  private progress: number = 0;
  private decision?: boolean;
  private syncPending: boolean = false;

  private sendBack(): void {
    if (this.surfaceId === 0) {
      nativeApp.appEvent(this.model.snapshot.id, 14, '');
    } else {
      nativeApp.surfaceEvent(this.surfaceId, this.model.snapshot.id, 14, '');
    }
  }

  private beginBack(event: GestureEvent): void {
    const snap = this.model.snapshot;
    const finger = event.fingerList[0];
    if (this.isDesktop || this.leaving || !snap.enabled || !finger ||
      finger.localX - event.offsetX > 30 || event.offsetX <= 0 ||
      !snap.subtitle || this.pageInfos.size() < 1 ||
      this.pageInfos.getAllPathName()[this.pageInfos.size() - 1] !== snap.subtitle) return;
    this.leaving = snap.subtitle;
    this.progress = 0;
    this.decision = undefined;
    this.pageInfos.pop(true);
    this.updateBack(event);
  }

  private updateBack(event: GestureEvent): void {
    if (!this.leaving || this.decision !== undefined) return;
    this.progress = Math.min(1, Math.max(0, event.offsetX / Math.max(1, this.model.snapshot.width)));
    this.swipeProxy?.updateTransition?.(this.progress);
  }

  private endBack(commit: boolean): void {
    if (!this.leaving) return;
    this.decision = commit;
    if (commit) this.swipeProxy?.finishTransition();
    else this.swipeProxy?.cancelTransition?.();
  }

  // ArkUI temporarily pops the destination while seeking. Only publish the
  // change to Swift once the transition commits. Cancellation restores ArkUI.
  // Leave systemTransition unset on the destination. SLIDE_RIGHT would run
  // to completion on its own clock while the user is still dragging.
  private backTransition(operation: NavigationOperation): NavigationAnimatedTransition | undefined {
    if (!this.leaving || operation !== NavigationOperation.POP) return undefined;
    const destination = this.leaving;
    return {
      isInteractive: true,
      transition: (proxy: NavigationTransitionProxy) => {
        this.swipeProxy = proxy;
        this.getUIContext().animateTo({ duration: 310, curve: Curve.Linear }, () => {
          this.travel = this.model.snapshot.width;
        });
        proxy.updateTransition?.(this.progress);
        if (this.decision !== undefined) this.endBack(this.decision);
      },
      onTransitionEnd: (success: boolean) => {
        if (this.leaving !== destination) return;
        const commit = success && this.decision === true && this.model.snapshot.subtitle === this.leaving;
        this.swipeProxy = undefined;
        this.leaving = '';
        this.travel = 0;
        if (commit) this.sendBack();
        else this.syncNavStack();
      }
    };
  }

  private resolvedDestinationBg(): string {
    if (this.themeSurfaceBg >= 0) {
      return formatArgb(this.themeSurfaceBg, this.themeDark ? '#ff000000' : '#fff2f2f7');
    }
    return this.themeDark ? '#ff000000' : '#fff2f2f7';
  }

  aboutToAppear(): void {
    this.syncNavStack();
  }

  // One Swift frame patches the stack's key and its children separately.
  // Wait for both before binding a destination to its retained page model.
  private scheduleSync(): void {
    if (this.isDesktop) {
      this.syncNavStack();
      return;
    }
    if (this.syncPending) return;
    this.syncPending = true;
    Promise.resolve().then(() => {
      this.syncPending = false;
      this.syncNavStack();
    });
  }

  private syncNavStack(): void {
    const snap = this.model.snapshot;
    if (this.leaving) return;
    const pageKey = snap.subtitle ?? '0';
    const depth = snap.intValue ?? 0;
    const pageModel = this.model.children.length > 0 ? this.model.children[0] : undefined;
    if (!pageModel) return;

    // A covered destination keeps its original ObjectLink. Refresh it in
    // place when Swift supplies the new page tree on return.
    const names = this.pageInfos.getAllPathName();
    const existing = this.pageCache.get(pageKey);
    if (existing && existing !== pageModel && (pageKey === '0' || names.includes(pageKey))) {
      existing.snapshot = pageModel.snapshot;
      existing.setChildrenIfChanged(pageModel.children);
    } else {
      this.pageCache.set(pageKey, pageModel);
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
        NavigationPage({
          navigationKey: name,
          destinationBg: this.resolvedDestinationBg(),
          model: this.pageCache.get(name) as GalleryModel,
          parentX: this.model.snapshot.x,
          parentY: this.model.snapshot.y - this.topSafeExt,
          parentOpacity: this.model.snapshot.opacity
        })
      }
    }
    .hideTitleBar(true)
    .backgroundColor(Color.Transparent)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .parallelGesture(
      PanGesture({ direction: PanDirection.Right })
        .onActionStart((event: GestureEvent) => this.beginBack(event))
        .onActionUpdate((event: GestureEvent) => this.updateBack(event))
        .onActionEnd((event: GestureEvent) => this.endBack(this.progress + event.velocityX * 0.12 /
          Math.max(1, this.model.snapshot.width) > 0.4))
        .onActionCancel(() => this.endBack(false))
    )
    .onDisAppear(() => {
      // A pop removes the path before ArkUI finishes rendering the departing
      // page. Keep its model through the last frame, including cancelled pops.
      if (!this.pageInfos.getAllPathName().includes(name) && this.model.snapshot.subtitle !== name) {
        this.pageCache.delete(name);
      }
    })
    .onBackPressed(() => {
      if ((this.model.snapshot.intValue ?? 0) > 0) {
        if (!this.leaving) this.sendBack();
        return true;
      }
      return false;
    })
  }

  build() {
    Navigation(this.pageInfos) {
      if (this.rootModel) {
        NavigationPage({
          model: this.rootModel,
          parentX: this.model.snapshot.x,
          parentY: this.model.snapshot.y - this.topSafeExt,
          parentOpacity: this.model.snapshot.opacity
        })
      }
    }
    .mode(NavigationMode.Stack)
    .hideTitleBar(true)
    .hideToolBar(true)
    .navDestination(this.buildDestination)
    .customNavContentTransition((_from: NavContentInfo, _to: NavContentInfo, operation: NavigationOperation) =>
      this.backTransition(operation))
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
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
  @Provide('isDesktop') isDesktop: boolean = {{IS_DESKTOP}};
  @Provide('surfaceId') surfaceId: number = 0;
  @Provide('sheetDrag') sheetDrag: SheetScrollGate | undefined = undefined;
  @Provide('tabBarInset') tabBarInset: number = 0;
  @Provide('navigationKey') navigationKey: string = '';
  @Provide('navigationOrigin') navigationOrigin: number = 0;
  @Provide('tabScrollPositions') tabScrollPositions: TabScrollPositions | undefined = undefined;
  @Provide('effectiveDark') effectiveDark: boolean = false;
  @Provide('themeDark') themeDark: boolean = false;
  @Provide('themeSurfaceBg') themeSurfaceBg: number = -1;
  @Provide('themeAccent') themeAccent: number = -1;
  @Provide('pxScale') pxScale: number = 3;
  @Provide('safeTop') safeTop: number = 0;
  @Provide('safeBottom') safeBottom: number = 0;
  @Provide('safeLeft') safeLeft: number = 0;
  @Provide('safeRight') safeRight: number = 0;
  @Provide('viewportHeight') viewportHeight: number = 0;
  @Provide({ allowOverride: 'drawerShift' }) drawerShift: number = 0;
  @Provide({ allowOverride: 'navigationTitleCollapsed' }) navigationTitleCollapsed: boolean = false;
  @StorageProp('crossSwiftIsDark') @Watch('onColorModeChange') isDark: boolean = false;
  @StorageProp('crossSwiftSafeTopPx') @Watch('onSafeAreaChange') safeTopPx: number = 0;
  @StorageProp('crossSwiftSafeBottomPx') @Watch('onSafeAreaChange') safeBottomPx: number = 0;
  @StorageProp('crossSwiftSafeLeftPx') @Watch('onSafeAreaChange') safeLeftPx: number = 0;
  @StorageProp('crossSwiftSafeRightPx') @Watch('onSafeAreaChange') safeRightPx: number = 0;
  private mounted: boolean = false;
  private viewportWidth: number = 0;
  private lastDismissKeyboardToken: number = 0;
  private keyboardListenerWindow: window.Window | undefined = undefined;
  private onKeyboardHeightChange: (heightPx: number) => void = (heightPx: number): void => {
    if (!this.mounted || this.surfaceId !== 0) return;
    const heightVp = this.pxToVpSafe(heightPx);
    this.emitEvent(0, 23, `${heightVp}|${this.viewportWidth}|${this.viewportHeight}`);
  };
  private lastSysBarDark: boolean | undefined = undefined;
  private lastSysBarBg: string = '';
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
    this.themeDark = this.isDark;
    const scale = this.getUIContext().vp2px(1);
    if (Number.isFinite(scale) && scale > 0) {
      this.pxScale = scale;
    }
    this.updateSafeAreaInsets(false);
    this.attachKeyboardHeightListener();
  }

  private dismissSoftKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_err) {
    }
    try {
      inputMethod.getController().stopInputSession().catch(() => {});
    } catch (_err) {
    }
  }

  private attachKeyboardHeightListener(): void {
    if (this.isDesktop || this.surfaceId !== 0 || this.keyboardListenerWindow) return;
    const bindWindow = (win: window.Window): void => {
      if (this.keyboardListenerWindow) return;
      this.keyboardListenerWindow = win;
      try {
        win.on('keyboardHeightChange', this.onKeyboardHeightChange);
      } catch (_err) {
      }
    };
    const stored = AppStorage.get<window.Window>('crossSwiftMainWindow');
    if (stored) {
      bindWindow(stored);
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx) {
        window.getLastWindow(ctx).then((win: window.Window) => {
          bindWindow(win);
        }).catch(() => {});
      }
    } catch (_err) {
    }
  }

  private detachKeyboardHeightListener(): void {
    const win = this.keyboardListenerWindow;
    this.keyboardListenerWindow = undefined;
    if (win) {
      try {
        win.off('keyboardHeightChange', this.onKeyboardHeightChange);
      } catch (_err) {
      }
    }
  }

  private pxToVpSafe(px: number): number {
    if (!Number.isFinite(px) || px <= 0) return 0;
    try {
      const vp = this.getUIContext().px2vp(px);
      if (Number.isFinite(vp) && vp >= 0) return vp;
    } catch (_err) {
    }
    return this.pxScale > 0 ? (px / this.pxScale) : px;
  }

  private updateSafeAreaInsets(pushToNative: boolean): void {
    if (this.isDesktop || this.surfaceId !== 0) return;
    const top = this.pxToVpSafe(this.safeTopPx);
    const bottom = this.pxToVpSafe(this.safeBottomPx);
    const left = this.pxToVpSafe(this.safeLeftPx);
    const right = this.pxToVpSafe(this.safeRightPx);
    const changed = Math.abs(this.safeTop - top) > 0.25 ||
      Math.abs(this.safeBottom - bottom) > 0.25 ||
      Math.abs(this.safeLeft - left) > 0.25 ||
      Math.abs(this.safeRight - right) > 0.25;
    if (changed) {
      this.safeTop = top;
      this.safeBottom = bottom;
      this.safeLeft = left;
      this.safeRight = right;
    }
    if (pushToNative) {
      try {
        nativeApp.setSafeAreaInsets(this.safeTop, this.safeLeft, this.safeBottom, this.safeRight);
      } catch (_err) {
      }
    }
  }

  onSafeAreaChange(): void {
    this.updateSafeAreaInsets(this.mounted);
  }

  private syncSystemBarStyle(): void {
    if (this.isDesktop || this.surfaceId !== 0 || this.windowTransparent) return;
    const dark = this.themeDark;
    const bgHex = this.themeSurfaceBg >= 0
      ? formatArgb(this.themeSurfaceBg, dark ? '#ff000000' : '#fff2f2f7')
      : (dark ? '#ff000000' : '#fff2f2f7');
    if (this.lastSysBarDark === dark && this.lastSysBarBg === bgHex) return;
    this.lastSysBarDark = dark;
    this.lastSysBarBg = bgHex;
    const contentColor = dark ? '#FFFFFFFF' : '#FF000000';
    const applyToWin = (win: window.Window): void => {
      try {
        win.setWindowSystemBarProperties({
          statusBarColor: '#00000000',
          navigationBarColor: '#00000000',
          statusBarContentColor: contentColor,
          navigationBarContentColor: contentColor,
          isStatusBarLightIcon: dark,
          isNavigationBarLightIcon: dark
        }).catch(() => {});
      } catch (_err) {
      }
      try {
        win.setWindowBackgroundColor(bgHex);
      } catch (_err) {
      }
    };
    const stored = AppStorage.get<window.Window>('crossSwiftMainWindow');
    if (stored) {
      applyToWin(stored);
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext();
      if (ctx) {
        window.getLastWindow(ctx).then((win: window.Window) => {
          applyToWin(win);
        }).catch(() => {});
      }
    } catch (_err) {
    }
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

  // Animate the entire layout transaction, including pinned actions, only when
  // settling. A drag frame must reach the screen without an implicit animation.
  private settlesSheet(envelope: HarmonyFrameEnvelope): boolean {
    if (this.isDesktop || envelope.mode !== 'delta') return false;
    return (envelope.upserts ?? []).some((next: RawGalleryNode) => {
      if (next.kind !== 'sheet' || next.sheetDragging) return false;
      const old = this.modelById.get(next.id)?.snapshot;
      return old?.kind === 'sheet' &&
        (old.sheetDragging === true || (old.intValue ?? 0) !== (next.intValue ?? 0));
    });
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
    if (envelope.dismissKeyboardToken !== undefined &&
      envelope.dismissKeyboardToken !== this.lastDismissKeyboardToken) {
      this.lastDismissKeyboardToken = envelope.dismissKeyboardToken;
      this.dismissSoftKeyboard();
    }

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
      this.syncThemeFromRoot(root);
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
      this.syncThemeFromRoot(root);
    }
  }

  private syncThemeFromRoot(root: GalleryModel | undefined): void {
    let foundSurface = -1;
    let foundAccent = -1;
    if (root) {
      const rs = root.snapshot;
      if (rs.background !== undefined && (((rs.background >>> 24) & 0xff) >= 240)) {
        foundSurface = rs.background >>> 0;
      } else {
        for (let i = 0; i < root.children.length; i++) {
          const cs = root.children[i].snapshot;
          if (cs.background !== undefined &&
            (((cs.background >>> 24) & 0xff) >= 240) &&
            cs.width >= rs.width - 4 &&
            cs.height >= rs.height - 4) {
            foundSurface = cs.background >>> 0;
            break;
          }
        }
      }
      for (let i = 0; i < root.children.length; i++) {
        const cs = root.children[i].snapshot;
        if (cs.kind === 'tabBar' && cs.tint !== undefined) {
          foundAccent = cs.tint >>> 0;
          break;
        }
      }
      if (foundAccent < 0) {
        this.modelById.forEach((m: GalleryModel) => {
          if (foundAccent < 0 && m.snapshot.tint !== undefined) {
            foundAccent = m.snapshot.tint >>> 0;
          }
        });
      }
    }
    this.themeSurfaceBg = foundSurface;
    this.themeAccent = foundAccent;
    this.themeDark = foundSurface >= 0 ? (colorLuminance(foundSurface) < 128) : this.effectiveDark;
    this.syncSystemBarStyle();
  }

  onColorModeChange(): void {
    this.effectiveDark = this.isDark;
    this.syncSystemBarStyle();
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
    this.detachKeyboardHeightListener();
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
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .backgroundColor(
      this.windowTransparent
        ? '#00000000'
        : (this.isDesktop
            ? (this.effectiveDark ? '#ff1b1b1f' : '#fff6f6f8')
            : (this.themeSurfaceBg >= 0
                ? formatArgb(this.themeSurfaceBg, this.themeDark ? '#ff000000' : '#fff2f2f7')
                : (this.themeDark ? '#ff000000' : '#fff2f2f7')))
    )
    .onKeyEvent((event: KeyEvent) => this.dispatchKey(event))
    .onAreaChange((_old: Area, area: Area) => {
      const width = Number(area.width);
      const height = Number(area.height);
      if (width <= 0 || height <= 0) return;
      this.viewportWidth = width;
      this.viewportHeight = height;
      const scale = this.getUIContext().vp2px(1);
      if (Number.isFinite(scale) && scale > 0) {
        this.pxScale = scale;
      }
      this.updateSafeAreaInsets(false);
      if (this.mounted) {
        if (this.surfaceId === 0) {
          this.updateSafeAreaInsets(true);
          nativeApp.resizeApp(width, height);
        } else {
          nativeApp.resizeSurface(this.surfaceId, width, height);
        }
      } else {
        this.mounted = true;
        if (!this.isDesktop && this.surfaceId === 0) {
          try {
            nativeApp.setSafeAreaInsets(this.safeTop, this.safeLeft, this.safeBottom, this.safeRight);
          } catch (_err) {
          }
        }
        const onTree = (json: string): void => {
          const envelope = JSON.parse(json) as HarmonyFrameEnvelope;
          if (envelope.mode === 'noop' || envelope.mode === 'full' || envelope.mode === 'delta') {
            if (this.settlesSheet(envelope)) {
              this.getUIContext().animateTo({ curve: curves.springMotion(0.36, 0.86) }, () => {
                this.applyEnvelope(envelope);
              });
            } else {
              this.applyEnvelope(envelope);
            }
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
          this.syncThemeFromRoot(this.tree);
        };
        if (this.surfaceId === 0) {
          nativeApp.mountApp(onTree, width, height, scale);
        } else {
          nativeApp.mountSurface(this.surfaceId, onTree, width, height, scale);
        }
        nativeApp.setColorScheme(this.isDark);
        this.syncSystemBarStyle();
      }
    })
  }
}
