import { displaySync } from '@kit.ArkGraphics2D';
import {
  ItemRestriction,
  LengthMetrics,
  PathShape,
  SegmentButton,
  SegmentButtonOptions,
  SegmentButtonTextItem,
  SymbolGlyphModifier,
  window
} from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { image } from '@kit.ImageKit';
import nativeApp from 'lib{{NATIVE_LIB_NAME}}.so';

// Empty unless the app opts in with HARMONY_SURFACE_LIBRARY. The named module
// must register an XComponent surface with the engine.
const NATIVE_SURFACE_LIBRARY: string = '{{NATIVE_SURFACE_LIB_NAME}}';
const SHOW_STYLE_SWITCHER: boolean = {{SHOW_STYLE_SWITCHER}};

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

function navBackArrowSvg24(): string {
  return 'M15 5 L8.5 12 L15 19';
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

function formatDateSummary(epochSec: number | undefined, mode: string): string {
  const d = dateFromEpochSec(epochSec);
  const pad = (n: number): string => String(n).padStart(2, '0');
  const dateStr = `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  const timeStr = `${pad(d.getHours())}:${pad(d.getMinutes())}`;
  if (mode === 'hourAndMinute') return timeStr;
  if (mode === 'date') return dateStr;
  return `${dateStr} ${timeStr}`;
}

function buildSegmentButtonsTuple(items: string[]): ItemRestriction<SegmentButtonTextItem> {
  const b0: SegmentButtonTextItem = { text: items.length > 0 ? items[0] : '' };
  const b1: SegmentButtonTextItem = { text: items.length > 1 ? items[1] : '' };
  if (items.length <= 2) {
    return [b0, b1];
  }
  const b2: SegmentButtonTextItem = { text: items[2] };
  if (items.length === 3) {
    return [b0, b1, b2];
  }
  const b3: SegmentButtonTextItem = { text: items[3] };
  if (items.length === 4) {
    return [b0, b1, b2, b3];
  }
  const b4: SegmentButtonTextItem = { text: items[4] };
  return [b0, b1, b2, b3, b4];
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
  itemIcons?: string[];
  itemIconVectors?: (TabIconVector | null)[];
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
  itemIcons?: string[];
  itemIconVectors?: (TabIconVector | null)[];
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
    itemIcons: raw.itemIcons,
    itemIconVectors: raw.itemIconVectors,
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

function cloneGalleryNodeWithWidth(src: GalleryNode, nextX: number, nextW: number): GalleryNode {
  return {
    id: src.id,
    kind: src.kind,
    x: nextX,
    y: src.y,
    width: nextW,
    height: src.height,
    text: src.text,
    label: src.label,
    placeholder: src.placeholder,
    secure: src.secure,
    multiline: src.multiline,
    plainTextField: src.plainTextField,
    dark: src.dark,
    image: src.image,
    imageTemplate: src.imageTemplate,
    fontSize: src.fontSize,
    fontWeight: src.fontWeight,
    fontFamily: src.fontFamily,
    textAlignment: src.textAlignment,
    lineSpacing: src.lineSpacing,
    tracking: src.tracking,
    underline: src.underline,
    lineLimit: src.lineLimit,
    path: src.path,
    clipPath: src.clipPath,
    rotation: src.rotation,
    scaleX: src.scaleX,
    scaleY: src.scaleY,
    dash: src.dash,
    foreground: src.foreground,
    background: src.background,
    border: src.border,
    borderWidth: src.borderWidth,
    radius: src.radius,
    opacity: src.opacity,
    blurRadius: src.blurRadius,
    backdropBlurRadius: src.backdropBlurRadius,
    grayscale: src.grayscale,
    isDark: src.isDark,
    shadowColor: src.shadowColor,
    shadowRadius: src.shadowRadius,
    shadowX: src.shadowX,
    shadowY: src.shadowY,
    windowTransparent: src.windowTransparent,
    windowBleed: src.windowBleed,
    windowCornerRadius: src.windowCornerRadius,
    clip: src.clip,
    scrollIndicators: src.scrollIndicators,
    scrollDirection: src.scrollDirection,
    scrollOffsetX: src.scrollOffsetX,
    scrollOffsetY: src.scrollOffsetY,
    selected: src.selected,
    enabled: src.enabled,
    hitTesting: src.hitTesting,
    gradientKind: src.gradientKind,
    gradientAngle: src.gradientAngle,
    gradientColors: src.gradientColors,
    boolValue: src.boolValue,
    doubleValue: src.doubleValue,
    minValue: src.minValue,
    maxValue: src.maxValue,
    stepValue: src.stepValue,
    intValue: src.intValue,
    items: src.items,
    itemIcons: src.itemIcons,
    itemIconVectors: src.itemIconVectors,
    title: src.title,
    subtitle: src.subtitle,
    styleName: src.styleName,
    canGoBack: src.canGoBack,
    tint: src.tint,
    alertActions: src.alertActions,
    children: src.children
  };
}

function refitSheetSubtree(
  model: GalleryModel,
  parentOldX: number,
  parentOldW: number,
  parentNewX: number,
  parentNewW: number,
  isRoot: boolean
): GalleryModel {
  const s = model.snapshot;
  const oldW = s.width;
  const localX = s.x - parentOldX;
  const pdx = parentNewW - parentOldW;
  let nextLocalX = localX;
  let nextW = oldW;

  if (isRoot) {
    nextLocalX = 0;
    nextW = parentNewW;
  } else if (pdx < -0.5) {
    const spansParent = oldW >= parentOldW * 0.45 && (localX + oldW) >= parentOldW - 36;
    const overflowsParent = (localX + oldW) > parentNewW + 1 && oldW > parentNewW * 0.45;
    const isCentered = Math.abs((localX + oldW * 0.5) - parentOldW * 0.5) <= 6 && localX >= 8;
    const isTrailing = localX > parentOldW * 0.45 && (localX + oldW) >= parentOldW - 56;
    if (spansParent || overflowsParent) {
      nextLocalX = Math.min(localX, Math.max(0, parentNewW - 16));
      nextW = Math.max(0, Math.min(parentNewW - nextLocalX, oldW + pdx));
    } else if (isCentered) {
      nextW = Math.min(oldW, parentNewW);
      nextLocalX = Math.max(0, (parentNewW - nextW) * 0.5);
    } else if (isTrailing) {
      nextW = Math.min(oldW, parentNewW);
      nextLocalX = Math.max(0, localX + pdx);
    } else {
      nextLocalX = localX;
      nextW = Math.min(oldW, Math.max(0, parentNewW - localX));
    }
  }

  const nextX = parentNewX + nextLocalX;
  const clonedSnap = cloneGalleryNodeWithWidth(s, nextX, nextW);
  const nextChildren: GalleryModel[] = [];
  for (let i = 0; i < model.children.length; i++) {
    nextChildren.push(refitSheetSubtree(model.children[i], s.x, oldW, nextX, nextW, false));
  }
  return new GalleryModel(clonedSnap, nextChildren);
}

function refitSheetModel(model: GalleryModel, targetWidth: number): GalleryModel {
  if (targetWidth <= 0 || model.snapshot.width <= targetWidth + 1) {
    return model;
  }
  return refitSheetSubtree(model, model.snapshot.x, model.snapshot.width, 0, targetWidth, true);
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

@Component
struct NativeTabBarHost {
  @ObjectLink @Watch('syncIndex') model: GalleryModel;
  @Prop bottomSafeExt: number = 0;
  @Consume('surfaceId') surfaceId: number;
  @Consume('themeDark') themeDark: boolean;
  @Consume('themeSurfaceBg') themeSurfaceBg: number;
  @Consume('themeAccent') themeAccent: number;
  @Consume('pxScale') pxScale: number;
  @State private activeIndex: number = 0;
  private controller: TabsController = new TabsController();

  aboutToAppear(): void {
    this.activeIndex = Math.max(0, this.model.snapshot.intValue ?? 0);
  }

  private syncIndex(): void {
    const next = Math.max(0, this.model.snapshot.intValue ?? 0);
    if (next !== this.activeIndex) {
      this.activeIndex = next;
      try {
        this.controller.changeIndex(next);
      } catch (_err) {
      }
    }
  }

  private isAppDark(): boolean {
    return this.model.snapshot.dark ?? this.themeDark;
  }

  private activeAccentNum(): number | undefined {
    if (this.model.snapshot.tint !== undefined) return this.model.snapshot.tint;
    return this.themeAccent >= 0 ? this.themeAccent : undefined;
  }

  private activeAccentHex(): string {
    return formatArgb(this.activeAccentNum(), '#ff0a59f7');
  }

  private barBgHex(): string {
    if (this.themeSurfaceBg >= 0) {
      return formatArgb(this.themeSurfaceBg, this.isAppDark() ? '#ff121215' : '#fff7f8fa');
    }
    return this.isAppDark() ? '#ff121215' : '#fff7f8fa';
  }

  private tabActiveFillHex(): string {
    const accentNum = this.activeAccentNum();
    if (accentNum !== undefined) {
      return argbWithAlpha(accentNum, this.isAppDark() ? 0x30 : 0x1a);
    }
    return '#180a59f7';
  }

  private tabIconAt(idx: number): string {
    const icons = this.model.snapshot.itemIcons;
    if (icons && idx >= 0 && idx < icons.length && icons[idx].length > 0) {
      return icons[idx];
    }
    return '';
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

  private hasIconAt(idx: number): boolean {
    return this.tabVectorAt(idx) !== undefined || this.tabIconAt(idx).length > 0;
  }

  private emitTabSelect(idx: number): void {
    if (this.surfaceId === 0) {
      nativeApp.appEvent(this.model.snapshot.id, 12, String(idx));
    } else {
      nativeApp.surfaceEvent(this.surfaceId, this.model.snapshot.id, 12, String(idx));
    }
  }

  @Builder
  private buildTabItem(label: string, idx: number) {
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
                .stroke(idx === this.activeIndex
                  ? this.activeAccentHex()
                  : (this.isAppDark() ? '#99ffffff' : '#80000000'))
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
                .fill(idx === this.activeIndex
                  ? this.activeAccentHex()
                  : (this.isAppDark() ? '#99ffffff' : '#80000000'))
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
        Path()
          .commands(scaleSvgPathToPx(tabIconSvg24(this.tabIconAt(idx)), (22 / 24) * this.pxScale))
          .width(22)
          .height(22)
          .fill(idx === this.activeIndex ? this.tabActiveFillHex() : '#00000000')
          .stroke(idx === this.activeIndex
            ? this.activeAccentHex()
            : (this.isAppDark() ? '#99ffffff' : '#80000000'))
          .strokeWidth(idx === this.activeIndex ? 2.0 : 1.7)
          .strokeLineCap(LineCapStyle.Round)
          .strokeLineJoin(LineJoinStyle.Round)
          .antiAlias(true)
          .hitTestBehavior(HitTestMode.None)
      }
      Text(label)
        .fontSize(this.hasIconAt(idx) ? 11 : 13)
        .fontWeight(idx === this.activeIndex ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(idx === this.activeIndex
          ? this.activeAccentHex()
          : (this.isAppDark() ? '#99ffffff' : '#80000000'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  private barHeightVp(): number {
    return this.model.snapshot.height > 0 ? this.model.snapshot.height : 56;
  }

  build() {
    Column() {
      Tabs({ barPosition: BarPosition.End, index: this.activeIndex, controller: this.controller }) {
        ForEach(this.model.snapshot.items ?? [], (label: string, idx: number) => {
          TabContent() {
            Column().width('100%').height(0)
          }
          .tabBar(this.buildTabItem(label, idx))
        }, (label: string, idx: number) => `${idx}_${label}`)
      }
      .width('100%')
      .height(this.barHeightVp())
      .barMode(BarMode.Fixed)
      .barHeight(this.barHeightVp())
      .barBackgroundColor(this.barBgHex())
      .divider({
        strokeWidth: 0.5,
        color: this.isAppDark() ? '#1fffffff' : '#14000000'
      })
      .scrollable(false)
      .animationDuration(0)
      .onTabBarClick((index: number) => {
        this.activeIndex = index;
        this.emitTabSelect(index);
      })
      if (this.bottomSafeExt > 0) {
        Row()
          .width('100%')
          .height(this.bottomSafeExt)
          .backgroundColor(this.barBgHex())
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.barBgHex())
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }
}

@Component
struct NativeSegmentButtonHost {
  @ObjectLink @Watch('syncState') model: GalleryModel;
  @Consume('surfaceId') surfaceId: number;
  @Consume('themeDark') @Watch('syncState') themeDark: boolean;
  @Consume('themeAccent') @Watch('syncState') themeAccent: number;
  @State tabOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: 'A' }, { text: 'B' }]
  });
  @State selectedIndexes: number[] = [0];

  aboutToAppear(): void {
    this.syncState();
  }

  private isAppDark(): boolean {
    return this.model.snapshot.dark ?? this.themeDark;
  }

  private activeAccentNum(): number | undefined {
    if (this.model.snapshot.tint !== undefined) return this.model.snapshot.tint;
    return this.themeAccent >= 0 ? this.themeAccent : undefined;
  }

  private resolveSelectedFg(): string {
    const accent = this.activeAccentNum();
    if (accent !== undefined) {
      const lum = colorLuminance(accent);
      if (this.isAppDark() && lum < 80) return '#ffffffff';
      if (!this.isAppDark() && lum > 200) return '#ff182431';
      return formatArgb(accent, '#ff0a59f7');
    }
    return this.isAppDark() ? '#ff5291ff' : '#ff0a59f7';
  }

  private syncState(): void {
    const items = this.model.snapshot.items ?? [];
    if (items.length < 2 || items.length > 5) return;
    const dark = this.isAppDark();
    const clampedIdx = Math.max(0, Math.min(items.length - 1, this.model.snapshot.intValue ?? 0));
    this.tabOptions = SegmentButtonOptions.tab({
      buttons: buildSegmentButtonsTuple(items),
      fontColor: dark ? '#a6ffffff' : '#99000000',
      selectedFontColor: this.resolveSelectedFg(),
      fontSize: 13,
      selectedFontSize: 13,
      fontWeight: FontWeight.Normal,
      selectedFontWeight: FontWeight.Medium,
      backgroundColor: dark ? '#1affffff' : '#12000000',
      selectedBackgroundColor: dark ? '#ff2c2c32' : '#ffffffff',
      backgroundBlurStyle: BlurStyle.NONE,
      textPadding: { top: 6, bottom: 6, left: 6, right: 6 }
    });
    if (this.selectedIndexes.length !== 1 || this.selectedIndexes[0] !== clampedIdx) {
      this.selectedIndexes = [clampedIdx];
    }
  }

  private emitSelect(idx: number): void {
    if (!this.model.snapshot.enabled) return;
    if (this.surfaceId === 0) {
      nativeApp.appEvent(this.model.snapshot.id, 12, String(idx));
    } else {
      nativeApp.surfaceEvent(this.surfaceId, this.model.snapshot.id, 12, String(idx));
    }
  }

  build() {
    if ((this.model.snapshot.items ?? []).length >= 2 && (this.model.snapshot.items ?? []).length <= 5) {
      Row() {
        SegmentButton({
          options: this.tabOptions,
          selectedIndexes: $selectedIndexes,
          onItemClicked: (index: number) => {
            this.emitSelect(index);
          }
        })
          .width('100%')
          .enabled(this.model.snapshot.enabled)
      }
      .width('100%')
      .height('100%')
      .opacity(this.model.snapshot.enabled ? 1 : 0.45)
      .alignItems(VerticalAlign.Center)
    } else {
      Row() {
        ForEach(this.model.snapshot.items ?? [], (item: string, idx: number) => {
          Text(item)
            .fontSize(13)
            .fontWeight(idx === (this.model.snapshot.intValue ?? 0) ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(idx === (this.model.snapshot.intValue ?? 0)
              ? this.resolveSelectedFg()
              : (this.isAppDark() ? '#a6ffffff' : '#99000000'))
            .textAlign(TextAlign.Center)
            .maxLines(1)
            .layoutWeight(1)
            .height('100%')
            .borderRadius(999)
            .backgroundColor(idx === (this.model.snapshot.intValue ?? 0)
              ? (this.isAppDark() ? '#ff2c2c32' : '#ffffffff')
              : '#00000000')
            .onClick(() => this.emitSelect(idx))
        }, (item: string, idx: number) => `${idx}_${item}`)
      }
      .width('100%')
      .height('100%')
      .padding(3)
      .borderRadius(999)
      .backgroundColor(this.isAppDark() ? '#1affffff' : '#12000000')
    }
  }
}

@Component
struct NativeDialogBridge {
  @ObjectLink model: GalleryModel;
  @Consume('surfaceId') surfaceId: number;
  @Consume('themeDark') themeDark: boolean;
  @Consume('themeAccent') themeAccent: number;
  private presentedId: number = -1;

  aboutToAppear(): void {
    this.presentIfNeeded();
  }

  private emitEvent(id: number, event: number, text: string): void {
    if (this.surfaceId === 0) {
      nativeApp.appEvent(id, event, text);
    } else {
      nativeApp.surfaceEvent(this.surfaceId, id, event, text);
    }
  }

  private presentIfNeeded(): void {
    const snap = this.model.snapshot;
    if (snap.id === this.presentedId) return;
    this.presentedId = snap.id;
    const isDark = snap.dark ?? this.themeDark;
    const accentHex = formatArgb(snap.tint !== undefined ? snap.tint : (this.themeAccent >= 0 ? this.themeAccent : undefined), '#ff0a59f7');
    const bgHex = isDark ? '#ff242428' : '#ffffffff';
    const actions: AlertActionNode[] = snap.alertActions && snap.alertActions.length > 0
      ? snap.alertActions
      : [{ title: 'OK', role: 'default', enabled: true }];

    if (snap.kind === 'confirmationDialog') {
      const sheets: SheetInfo[] = [];
      let cancelIdx = -1;
      let cancelTitle = '';
      for (let i = 0; i < actions.length; i++) {
        const act = actions[i];
        if (act.role === 'cancel' && cancelIdx < 0) {
          cancelIdx = i;
          cancelTitle = act.title;
        } else {
          const actionIndex = i;
          sheets.push({
            title: act.title,
            action: () => {
              this.emitEvent(snap.id, 12, String(actionIndex));
            }
          });
        }
      }
      if (sheets.length === 0 && cancelIdx >= 0) {
        const idx = cancelIdx;
        sheets.push({
          title: cancelTitle,
          action: () => {
            this.emitEvent(snap.id, 12, String(idx));
          }
        });
        cancelIdx = -1;
      }
      const options: ActionSheetOptions = {
        title: snap.title ?? '',
        message: snap.subtitle ?? '',
        autoCancel: true,
        alignment: DialogAlignment.Bottom,
        backgroundColor: bgHex,
        sheets: sheets,
        confirm: cancelIdx >= 0 ? {
          value: cancelTitle,
          action: () => {
            this.emitEvent(snap.id, 12, String(cancelIdx));
          }
        } : undefined,
        cancel: () => {
          this.emitEvent(snap.id, 15, '');
        }
      };
      this.getUIContext().showActionSheet(options);
    } else {
      const buttons: AlertDialogButtonOptions[] = actions.map((act: AlertActionNode, idx: number): AlertDialogButtonOptions => ({
        value: act.title,
        enabled: act.enabled,
        fontColor: act.role === 'destructive'
          ? '#ffe84026'
          : (act.role === 'cancel' ? (isDark ? '#ccffffff' : '#99000000') : accentHex),
        style: act.role === 'default' && idx === actions.length - 1
          ? DialogButtonStyle.HIGHLIGHT
          : DialogButtonStyle.DEFAULT,
        action: () => {
          this.emitEvent(snap.id, 12, String(idx));
        }
      }));
      this.getUIContext().showAlertDialog({
        title: snap.title ?? '',
        message: snap.subtitle ?? '',
        autoCancel: true,
        alignment: DialogAlignment.Center,
        backgroundColor: bgHex,
        buttons: buttons,
        cancel: () => {
          this.emitEvent(snap.id, 15, '');
        }
      });
    }
  }

  build() {
    Column().width(0).height(0).hitTestBehavior(HitTestMode.None)
  }
}

@Component
struct NativeSheetBodyHost {
  @ObjectLink model: GalleryModel;
  @Prop targetWidth: number = 0;
  @Prop bottomInset: number = 0;
  @Provide({ allowOverride: 'inSheet' }) inSheet: boolean = true;

  private refitted(): GalleryModel {
    return refitSheetModel(this.model, this.targetWidth);
  }

  private isFullWidthSheet(): boolean {
    const fitted = this.refitted();
    return this.targetWidth <= 0 || fitted.snapshot.width >= this.targetWidth - 4;
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        ForEach(this.refitted().children, (child: GalleryModel) => {
          GalleryElement({
            model: child,
            parentX: this.refitted().snapshot.x,
            parentY: this.refitted().snapshot.y,
            parentOpacity: this.refitted().snapshot.opacity
          })
        }, (child: GalleryModel) => String(child.snapshot.id))
      }
      .width(this.refitted().snapshot.width)
      .height(this.refitted().snapshot.height)
    }
    .width('100%')
    .alignItems(this.isFullWidthSheet() ? HorizontalAlign.Start : HorizontalAlign.Center)
    .padding({
      left: this.isFullWidthSheet() ? 0 : 16,
      right: this.isFullWidthSheet() ? 0 : 16,
      top: 4,
      bottom: Math.max(16, this.bottomInset)
    })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }
}

@Component
struct NativeSheetHost {
  @ObjectLink model: GalleryModel;
  @Consume('surfaceId') surfaceId: number;
  @Consume('themeDark') themeDark: boolean;
  @Consume('themeSurfaceBg') themeSurfaceBg: number;
  @Consume('viewportWidth') viewportWidth: number;
  @Consume('safeBottom') safeBottom: number;
  @State private sheetOpen: boolean = true;
  private dismissed: boolean = false;

  private surfaceHex(): string {
    if (this.themeSurfaceBg >= 0) {
      return formatArgb(this.themeSurfaceBg, this.themeDark ? '#ff18181b' : '#fff7f8fa');
    }
    return this.themeDark ? '#ff18181b' : '#fff7f8fa';
  }

  private sendDismiss(): void {
    this.sheetOpen = false;
    if (this.dismissed) return;
    this.dismissed = true;
    if (this.surfaceId === 0) {
      nativeApp.appEvent(this.model.snapshot.id, 15, '');
    } else {
      nativeApp.surfaceEvent(this.surfaceId, this.model.snapshot.id, 15, '');
    }
  }

  @Builder
  private buildSheetBody() {
    NativeSheetBodyHost({
      model: this.model,
      targetWidth: this.viewportWidth,
      bottomInset: this.safeBottom
    })
  }

  build() {
    Column()
      .width(0)
      .height(0)
      .hitTestBehavior(HitTestMode.None)
      .bindSheet(this.sheetOpen, this.buildSheetBody(), {
        detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        preferType: SheetType.BOTTOM,
        dragBar: true,
        showClose: true,
        backgroundColor: this.surfaceHex(),
        maskColor: '#52000000',
        onWillDismiss: (action: DismissSheetAction) => {
          action.dismiss();
          this.sendDismiss();
        },
        onDisappear: () => {
          this.sendDismiss();
        }
      })
  }
}

@Component
struct GalleryElement {
  @ObjectLink model: GalleryModel;
  @Prop parentX: number = 0;
  @Prop parentY: number = 0;
  @Prop parentOpacity: number = 1;
  @Prop navTopInset: number = 0;
  @Prop extraHeight: number = 0;
  @Prop yShift: number = 0;
  @Consume('uiStyle') uiStyle: string;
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
  @Consume('inSheet') inSheet: boolean;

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
      this.pxScale,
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

  private isAppDark(): boolean {
    return this.model.snapshot.dark ?? this.themeDark;
  }

  private activeAccentNum(): number | undefined {
    if (this.model.snapshot.tint !== undefined) return this.model.snapshot.tint;
    return this.themeAccent >= 0 ? this.themeAccent : undefined;
  }

  private activeAccentHex(): string {
    return this.color(this.activeAccentNum(), this.isIOS() ? '#ff007aff' : '#ff0a59f7');
  }

  private activeSurfaceHex(fallbackLight: string, fallbackDark: string): string {
    if (this.themeSurfaceBg >= 0) {
      return formatArgb(this.themeSurfaceBg, this.isAppDark() ? fallbackDark : fallbackLight);
    }
    return this.isAppDark() ? fallbackDark : fallbackLight;
  }

  private isGroupedCard(): boolean {
    const snap = this.model.snapshot;
    return !this.isDesktop && !this.isIOS() &&
      snap.radius >= 22 &&
      snap.borderWidth === 0 &&
      (snap.background === 0xffffffff || snap.background === 0xff1c1c1f || snap.background === 0xff1c1c1e);
  }

  private isGroupedSectionContainer(): boolean {
    if (this.isDesktop || this.isIOS()) return false;
    const rows = this.groupedRows();
    if (rows.length === 0) return false;
    for (let i = 1; i < rows.length; i++) {
      if (rows[i].snapshot.y < rows[i - 1].snapshot.y + rows[i - 1].snapshot.height - 2) {
        return false;
      }
    }
    let allListItems = true;
    for (let i = 0; i < rows.length; i++) {
      if (rows[i].snapshot.kind !== 'listItem') {
        allListItems = false;
        break;
      }
    }
    if (allListItems) return true;
    return this.isGroupedCard() && rows.length >= 2;
  }

  private isDividerChild(child: GalleryModel): boolean {
    const s = child.snapshot;
    if (s.kind === 'divider') return true;
    if (s.height <= 2 && child.children.length === 1 && child.children[0].snapshot.kind === 'divider') {
      return true;
    }
    return false;
  }

  private groupedRows(): GalleryModel[] {
    const out: GalleryModel[] = [];
    const kids = this.model.children;
    for (let i = 0; i < kids.length; i++) {
      if (!this.isDividerChild(kids[i])) {
        out.push(kids[i]);
      }
    }
    return out;
  }

  private hasInteractiveDescendant(node: GalleryModel, depth: number = 0): boolean {
    const s = node.snapshot;
    if (s.kind === 'button' || s.kind === 'semanticButton') return true;
    if (depth >= 4) return false;
    for (let i = 0; i < node.children.length; i++) {
      if (this.hasInteractiveDescendant(node.children[i], depth + 1)) return true;
    }
    return false;
  }

  private groupedCardBgHex(): string {
    const snap = this.model.snapshot;
    if (this.isAppDark()) {
      if (this.themeSurfaceBg === 0xff09090b &&
        (snap.background === 0xff1c1c1f || snap.background === 0xff1c1c1e || snap.background === 0xffffffff || snap.background === undefined)) {
        return '#ff121216';
      }
      if (snap.background !== undefined && snap.background !== 0xffffffff) {
        return formatArgb(snap.background, '#ff1c1c1f');
      }
      return '#ff1c1c1f';
    }
    if (snap.background !== undefined) {
      return formatArgb(snap.background, '#ffffffff');
    }
    return '#ffffffff';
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
    if (this.isGroupedSectionContainer()) {
      return '#00000000';
    }
    if (!this.isDesktop && !this.isIOS() && this.themeSurfaceBg >= 0 &&
      snap.radius === 0 && snap.borderWidth === 0 && snap.width >= 300 &&
      (snap.background === 0xfff2f2f7 || snap.background === 0xff000000)) {
      return '#00000000';
    }
    if (this.isGroupedCard() && this.isAppDark() && this.themeSurfaceBg === 0xff09090b) {
      return '#ff121216';
    }
    return this.color(snap.background, '#00000000');
  }

  private groupedListRowBgHex(): string {
    if (this.model.snapshot.background === undefined) {
      return '#00000000';
    }
    return this.groupedCardBgHex();
  }

  private resolvedRadius(): number {
    if (this.isGroupedCard()) {
      return 16;
    }
    return this.model.snapshot.radius;
  }

  private resolvedBorderWidth(): number {
    const snap = this.model.snapshot;
    if (snap.kind === 'path' || snap.kind === 'sheet') return 0;
    if (this.isGroupedCard()) {
      const sameAsSurface = this.themeSurfaceBg >= 0 && snap.background === this.themeSurfaceBg;
      return (sameAsSurface || this.isAppDark()) ? 0.8 : 0.5;
    }
    return snap.borderWidth;
  }

  private resolvedBorderColor(): string {
    const snap = this.model.snapshot;
    if (snap.kind === 'path' || snap.kind === 'sheet') return '#00000000';
    if (this.isGroupedCard()) {
      if (this.isAppDark()) return '#1fffffff';
      const sameAsSurface = this.themeSurfaceBg >= 0 && snap.background === this.themeSurfaceBg;
      return sameAsSurface ? '#1609090b' : '#0f000000';
    }
    return this.color(snap.border, '#00000000');
  }

  private touchesSafeTop(): boolean {
    return !this.isDesktop && !this.inSheet && this.safeTop > 0 &&
      Math.abs(this.model.snapshot.y - this.safeTop) <= 2;
  }

  private touchesSafeBottom(): boolean {
    const absBottom = this.model.snapshot.y + this.model.snapshot.height + this.extraHeight;
    return !this.isDesktop && !this.inSheet && this.safeBottom > 0 && this.viewportHeight > 0 &&
      Math.abs(absBottom - (this.viewportHeight - this.safeBottom)) <= 2;
  }

  private safeTopExtension(): number {
    const k = this.model.snapshot.kind;
    if (k === 'navStack' || k === 'navBar' || k === 'scroll') {
      return this.touchesSafeTop() ? this.safeTop : 0;
    }
    return 0;
  }

  private safeBottomExtension(): number {
    const k = this.model.snapshot.kind;
    if (k === 'tabBar' || k === 'navStack' || k === 'scroll') {
      return this.touchesSafeBottom() ? this.safeBottom : 0;
    }
    return 0;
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

        if (SHOW_STYLE_SWITCHER) {
          Row() {
            Button('iOS 27', { type: ButtonType.Capsule })
              .height(32)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.activeAccentHex())
              .backgroundColor(this.isAppDark() ? '#28ffffff' : '#e8ffffff')
              .border({ width: 0.8, color: this.isAppDark() ? '#33ffffff' : '#ccffffff' })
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
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.resolvedNavTopInset() })
    } else {
      // HarmonyOS Native navigation header
      Row({ space: 10 }) {
        if (this.model.snapshot.canGoBack) {
          Button({ type: ButtonType.Circle }) {
            Path().commands(scaleSvgPathToPx(navBackArrowSvg24(), (18 / 24) * this.pxScale))
              .width(18)
              .height(18)
              .fill('#00000000')
              .stroke(this.isAppDark() ? '#e6ffffff' : '#ff182431')
              .strokeWidth(2.0)
              .strokeLineCap(LineCapStyle.Round)
              .strokeLineJoin(LineJoinStyle.Round)
              .antiAlias(true)
              .hitTestBehavior(HitTestMode.None)
          }
          .width(38)
          .height(38)
          .backgroundColor(this.isAppDark() ? '#18ffffff' : '#0d000000')
          .onClick(() => this.emitEvent(this.model.snapshot.id, 14, ''))
        }
        Text(this.model.snapshot.title ?? '')
          .fontSize(this.model.snapshot.canGoBack ? 20 : 22)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isAppDark() ? '#f2ffffff' : '#ff182431')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (SHOW_STYLE_SWITCHER) {
          Button('HarmonyOS', { type: ButtonType.Capsule })
            .height(32)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.activeAccentHex())
            .backgroundColor(this.activeAccentNum() !== undefined
              ? argbWithAlpha(this.activeAccentNum() as number, this.isAppDark() ? 0x2e : 0x18)
              : '#180a59f7')
            .onClick(() => {
              this.uiStyle = 'ios';
            })
        }
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.resolvedNavTopInset(), left: 16, right: 16 })
      .backgroundColor(this.activeSurfaceHex('#fff1f3f5', '#ff09090b'))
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
    if (!this.isIOS()) {
      NativeSegmentButtonHost({ model: this.model })
    } else {
      Row() {
        ForEach(this.model.snapshot.items ?? [], (item: string, idx: number) => {
          Text(item)
            .fontSize(13)
            .fontWeight(idx === (this.model.snapshot.intValue ?? 0) ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(idx === (this.model.snapshot.intValue ?? 0)
              ? '#ff000000'
              : '#ff3c3c43')
            .textAlign(TextAlign.Center)
            .maxLines(1)
            .layoutWeight(1)
            .height('100%')
            .borderRadius(999)
            .backgroundColor(idx === (this.model.snapshot.intValue ?? 0)
              ? '#ffffffff'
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
      .backgroundColor('#1f767680')
    }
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
    const accentNum = this.activeAccentNum();
    const accent = isDestructive
      ? (this.isIOS() ? '#ffff3b30' : '#ffe84026')
      : this.color(accentNum, this.isIOS() ? '#ff007aff' : '#ff0a59f7');
    if (style === 'borderedProminent' || style === 'filled') return accent;
    if (style === 'borderless' || style === 'link' || style === 'plain') return '#00000000';
    if (isDestructive) {
      return this.isAppDark() ? '#2ee84026' : '#18e84026';
    }
    if (accentNum !== undefined) {
      return argbWithAlpha(accentNum, this.isAppDark() ? 0x2e : 0x1c);
    }
    return this.isAppDark() ? '#1fffffff' : (this.isIOS() ? '#1f767680' : '#0f000000');
  }

  private resolveButtonFg(): string {
    const snap = this.model.snapshot;
    const isDestructive = snap.subtitle === 'destructive';
    const style = snap.styleName ?? 'bordered';
    const accentNum = this.activeAccentNum();
    if (style === 'borderedProminent' || style === 'filled') {
      if (isDestructive) return '#ffffffff';
      return onAccentInk(accentNum);
    }
    if (isDestructive) return this.isIOS() ? '#ffff3b30' : '#ffe84026';
    return this.color(accentNum, this.isIOS() ? '#ff007aff' : '#ff0a59f7');
  }

  private tabIconAt(idx: number): string {
    const icons = this.model.snapshot.itemIcons;
    if (icons && idx >= 0 && idx < icons.length && icons[idx].length > 0) {
      return icons[idx];
    }
    return '';
  }

  private tabActiveFillHex(): string {
    const accentNum = this.activeAccentNum();
    if (accentNum !== undefined) {
      return argbWithAlpha(accentNum, this.isAppDark() ? 0x30 : 0x1a);
    }
    return '#180a59f7';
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

  @Builder
  private renderTabBar() {
    if (!this.isIOS()) {
      NativeTabBarHost({ model: this.model, bottomSafeExt: this.safeBottomExtension() })
    } else {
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
                          : (this.isAppDark() ? '#99ffffff' : '#80000000'))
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
                          : (this.isAppDark() ? '#99ffffff' : '#80000000'))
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
                    : (this.isAppDark() ? '#99ffffff' : '#80000000'))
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
                  : (this.isAppDark() ? '#99ffffff' : '#80000000'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .borderRadius(999)
            .backgroundColor(idx === (this.model.snapshot.intValue ?? 0) ? this.tabActiveFillHex() : '#00000000')
            .onClick(() => this.emitEvent(this.model.snapshot.id, 12, String(idx)))
          }, (label: string, idx: number) => `${idx}_${label}`)
        }
        .width('100%')
        .height(56)
        .padding(4)
        .borderRadius(28)
        .backgroundColor(this.isAppDark() ? '#e61c1c20' : '#ecffffff')
        .border({ width: 0.8, color: this.isAppDark() ? '#28ffffff' : '#ccffffff' })
        .shadow({ radius: 14, color: '#26000000', offsetY: 4 })
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 16, top: 6, bottom: 6 + this.safeBottomExtension() })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private renderMenuPicker() {
    if (!this.isIOS()) {
      Select((this.model.snapshot.items ?? []).map((label: string): SelectOption => ({ value: label })))
        .selected(Math.max(0, this.model.snapshot.intValue ?? 0))
        .value(this.model.snapshot.title ?? this.model.snapshot.text ?? '')
        .font({ size: 14, weight: FontWeight.Medium })
        .fontColor(this.activeAccentHex())
        .selectedOptionFont({ size: 14, weight: FontWeight.Medium })
        .selectedOptionFontColor(this.activeAccentHex())
        .selectedOptionBgColor(this.activeAccentNum() !== undefined
          ? argbWithAlpha(this.activeAccentNum() as number, this.isAppDark() ? 0x2e : 0x18)
          : '#180a59f7')
        .optionFont({ size: 14, weight: FontWeight.Normal })
        .optionFontColor(this.isAppDark() ? '#e6ffffff' : '#ff182431')
        .optionBgColor(this.isAppDark() ? '#ff242428' : '#ffffffff')
        .menuBackgroundColor(this.isAppDark() ? '#ff242428' : '#ffffffff')
        .arrowModifier(new SymbolGlyphModifier($r('sys.symbol.chevron_down')).fontColor([this.activeAccentHex()]))
        .backgroundColor(this.activeAccentNum() !== undefined
          ? argbWithAlpha(this.activeAccentNum() as number, this.isAppDark() ? 0x2e : 0x16)
          : '#120a59f7')
        .controlSize(ControlSize.SMALL)
        .enabled(this.model.snapshot.enabled)
        .width('100%')
        .height('100%')
        .onSelect((idx: number, _val: string) => {
          this.emitEvent(this.model.snapshot.id, 12, String(idx));
        })
    } else {
      Button((this.model.snapshot.title ?? '') + ' ⌄', { type: ButtonType.Capsule })
        .width('100%')
        .height('100%')
        .fontSize(14)
        .fontColor('#ff007aff')
        .backgroundColor('#1f767680')
        .bindMenu((this.model.snapshot.items ?? []).map((label: string, idx: number): MenuElement => ({
          value: idx === (this.model.snapshot.intValue ?? 0) ? '✓ ' + label : label,
          action: () => this.emitEvent(this.model.snapshot.id, 12, String(idx))
        })))
    }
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
    Search({
      value: this.resolvedSearchText(),
      placeholder: this.resolvedSearchPlaceholder()
    })
      .width('100%')
      .height('100%')
      .margin(0)
      .backgroundColor(this.isNodeDark() ? '#1cffffff' : '#0f000000')
      .fontColor(this.color(this.model.snapshot.foreground, this.isNodeDark() ? '#f2ffffff' : '#ff182431'))
      .placeholderColor(this.isNodeDark() ? '#80ffffff' : '#73000000')
      .placeholderFont({ size: 15, weight: FontWeight.Normal })
      .textFont({ size: 15, weight: FontWeight.Normal })
      .searchIcon({ size: 16, color: this.isNodeDark() ? '#99ffffff' : '#80000000' })
      .cancelButton({
        style: CancelButtonStyle.INPUT,
        icon: { size: 16, color: this.isNodeDark() ? '#99ffffff' : '#80000000' }
      })
      .caretStyle({ color: this.activeAccentHex() })
      .enabled(this.model.snapshot.enabled)
      .onEditChange((isEditing: boolean) => this.action(isEditing ? 8 : 9))
      .onSubmit((_value: string) => this.emitEvent(this.model.snapshot.id, 16, ''))
      .onChange((value: string) => {
        if (value !== this.resolvedSearchText()) {
          this.emitEvent(this.model.snapshot.id, 7, value);
        }
      })
  }

  private openNativeDateOrTimeDialog(): void {
    const snap = this.model.snapshot;
    const mode = snap.subtitle ?? 'dateAndTime';
    const current = dateFromEpochSec(snap.doubleValue);
    const accent = this.activeAccentHex();
    const bgHex = this.isAppDark() ? '#ff242428' : '#ffffffff';
    const textHex = this.isAppDark() ? '#e6ffffff' : '#ff182431';
    const dimHex = this.isAppDark() ? '#66ffffff' : '#66182431';
    if (mode === 'hourAndMinute') {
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
          this.emitEvent(snap.id, 20, String(next.getTime() / 1000));
        }
      });
    } else {
      this.getUIContext().showDatePickerDialog({
        start: datePickerStartDate(snap.minValue, snap.maxValue),
        end: datePickerEndDate(snap.minValue, snap.maxValue),
        selected: current,
        showTime: mode === 'dateAndTime',
        useMilitaryTime: true,
        backgroundColor: bgHex,
        selectedTextStyle: { color: accent, font: { size: 20, weight: FontWeight.Bold } },
        textStyle: { color: textHex, font: { size: 16 } },
        disappearTextStyle: { color: dimHex, font: { size: 14 } },
        acceptButtonStyle: { fontColor: accent },
        cancelButtonStyle: { fontColor: this.isAppDark() ? '#ccffffff' : '#99000000' },
        onDateAccept: (val: Date) => {
          this.emitEvent(snap.id, 20, String(val.getTime() / 1000));
        }
      });
    }
  }

  @Builder
  private renderDatePicker() {
    if (this.model.snapshot.styleName === 'graphical' || this.model.snapshot.styleName === 'wheel' ||
      this.model.snapshot.height >= 120) {
      if ((this.model.snapshot.subtitle ?? 'dateAndTime') === 'hourAndMinute') {
        TimePicker({ selected: dateFromEpochSec(this.model.snapshot.doubleValue) })
          .useMilitaryTime(true)
          .selectedTextStyle({ color: this.activeAccentHex(), font: { size: 18, weight: FontWeight.Bold } })
          .textStyle({ color: this.isAppDark() ? '#ccffffff' : '#ff182431', font: { size: 15 } })
          .disappearTextStyle({ color: this.isAppDark() ? '#66ffffff' : '#66182431', font: { size: 13 } })
          .enabled(this.model.snapshot.enabled)
          .width('100%')
          .height('100%')
          .onChange((res: TimePickerResult) => {
            const next = dateFromEpochSec(this.model.snapshot.doubleValue);
            next.setHours(res.hour, res.minute, 0, 0);
            this.emitEvent(this.model.snapshot.id, 20, String(next.getTime() / 1000));
          })
      } else {
        DatePicker({
          start: datePickerStartDate(this.model.snapshot.minValue, this.model.snapshot.maxValue),
          end: datePickerEndDate(this.model.snapshot.minValue, this.model.snapshot.maxValue),
          selected: dateFromEpochSec(this.model.snapshot.doubleValue)
        })
          .selectedTextStyle({ color: this.activeAccentHex(), font: { size: 18, weight: FontWeight.Bold } })
          .textStyle({ color: this.isAppDark() ? '#ccffffff' : '#ff182431', font: { size: 15 } })
          .disappearTextStyle({ color: this.isAppDark() ? '#66ffffff' : '#66182431', font: { size: 13 } })
          .enabled(this.model.snapshot.enabled)
          .width('100%')
          .height('100%')
          .onDateChange((val: Date) => {
            this.emitEvent(this.model.snapshot.id, 20, String(val.getTime() / 1000));
          })
      }
    } else {
      Button(formatDateSummary(this.model.snapshot.doubleValue, this.model.snapshot.subtitle ?? 'dateAndTime'),
        { type: ButtonType.Capsule })
        .width('100%')
        .height('100%')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.activeAccentHex())
        .backgroundColor(this.activeAccentNum() !== undefined
          ? argbWithAlpha(this.activeAccentNum() as number, this.isAppDark() ? 0x2e : 0x18)
          : '#180a59f7')
        .enabled(this.model.snapshot.enabled)
        .opacity(this.model.snapshot.enabled ? 1 : 0.45)
        .onClick(() => {
          if (this.model.snapshot.enabled) {
            this.openNativeDateOrTimeDialog();
          }
        })
    }
  }

  @Builder
  private renderGroupedList() {
    List() {
      ListItemGroup() {
        ForEach(this.groupedRows(), (row: GalleryModel) => {
          if (this.hasInteractiveDescendant(row)) {
            ListItem() {
              Stack({ alignContent: Alignment.TopStart }) {
                GalleryElement({
                  model: row,
                  parentX: this.model.snapshot.x,
                  parentY: row.snapshot.y,
                  parentOpacity: this.model.snapshot.opacity
                })
              }
              .width('100%')
              .height(row.snapshot.height)
            }
            .stateStyles({
              normal: {
                .backgroundColor(this.groupedListRowBgHex())
              },
              pressed: {
                .backgroundColor(this.isAppDark() ? '#1fffffff' : '#0d000000')
              }
            })
          } else {
            ListItem() {
              Stack({ alignContent: Alignment.TopStart }) {
                GalleryElement({
                  model: row,
                  parentX: this.model.snapshot.x,
                  parentY: row.snapshot.y,
                  parentOpacity: this.model.snapshot.opacity
                })
              }
              .width('100%')
              .height(row.snapshot.height)
            }
            .backgroundColor(this.groupedListRowBgHex())
          }
        }, (row: GalleryModel) => String(row.snapshot.id))
      }
      .divider({
        strokeWidth: 0.5,
        color: this.isAppDark() ? '#1fffffff' : '#14000000',
        startMargin: 16,
        endMargin: 16
      })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .enableScrollInteraction(false)
    .borderRadius(this.isGroupedCard() ? 16 : 0)
    .backgroundColor(this.groupedListRowBgHex())
    .clip(this.isGroupedCard())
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
      NavStackHost({ model: this.model, topSafeExt: this.safeTopExtension() })
    } else if (this.model.snapshot.kind === 'navBar') {
      this.renderNavBar()
    } else if (this.model.snapshot.kind === 'tabBar') {
      this.renderTabBar()
    } else if (this.model.snapshot.kind === 'alert' || this.model.snapshot.kind === 'confirmationDialog') {
      if (!this.isIOS()) {
        NativeDialogBridge({ model: this.model })
      } else {
        this.renderAlert()
      }
    } else if (this.model.snapshot.kind === 'sheet' && !this.isIOS() && !this.isDesktop) {
      NativeSheetHost({ model: this.model })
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
      this.renderMenuPicker()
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
          ForEach(this.model.children, (child: GalleryModel) => {
            GalleryElement({
              model: child,
              parentX: this.model.snapshot.x,
              parentY: this.model.snapshot.y - this.safeTopExtension(),
              parentOpacity: this.model.snapshot.opacity
            })
          }, (child: GalleryModel) => String(child.snapshot.id))
        }
        .width(this.model.children.length > 0 ? this.model.children[0].snapshot.width : this.model.snapshot.width)
        .height((this.model.children.length > 0 ? this.model.children[0].snapshot.height : this.model.snapshot.height)
          + this.safeTopExtension() + this.safeBottomExtension())
      }
      .align(Alignment.TopStart)
      .width('100%')
      .height('100%')
      .scrollable(this.model.snapshot.scrollDirection === 'both' ? ScrollDirection.FREE :
        this.model.snapshot.scrollDirection === 'horizontal' ? ScrollDirection.Horizontal : ScrollDirection.Vertical)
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
    } else if (this.isGroupedSectionContainer()) {
      this.renderGroupedList()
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
    .height(this.model.snapshot.height + this.extraHeight + this.safeTopExtension() + this.safeBottomExtension())
    .position({
      x: this.model.snapshot.x - this.parentX,
      y: this.model.snapshot.y - this.parentY - this.safeTopExtension() + this.yShift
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

@Component
struct NavStackHost {
  @ObjectLink @Watch('syncNavStack') model: GalleryModel;
  @Prop topSafeExt: number = 0;
  @Consume('uiStyle') uiStyle: string;
  @Consume('surfaceId') surfaceId: number;
  @Consume('themeDark') themeDark: boolean;
  @Consume('themeSurfaceBg') themeSurfaceBg: number;
  @State private rootModel: GalleryModel | undefined = undefined;
  private pageInfos: NavPathStack = new NavPathStack();
  private pageCache: Map<string, GalleryModel> = new Map<string, GalleryModel>();

  private resolvedDestinationBg(): string {
    if (this.themeSurfaceBg >= 0) {
      return formatArgb(this.themeSurfaceBg, this.themeDark ? '#ff09090b' : '#fff1f3f5');
    }
    if (this.themeDark) return '#ff09090b';
    return this.uiStyle === 'ios' ? '#fff2f2f7' : '#fff1f3f5';
  }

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
            parentY: this.model.snapshot.y - this.topSafeExt,
            parentOpacity: this.model.snapshot.opacity
          })
        }
        .width('100%')
        .height('100%')
      }
    }
    .hideTitleBar(true)
    .backgroundColor(this.resolvedDestinationBg())
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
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
            parentY: this.model.snapshot.y - this.topSafeExt,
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
  @Provide('uiStyle') uiStyle: string = '{{INITIAL_UI_STYLE}}';
  @Provide('isDesktop') isDesktop: boolean = {{IS_DESKTOP}};
  @Provide('surfaceId') surfaceId: number = 0;
  @Provide('effectiveDark') effectiveDark: boolean = false;
  @Provide('themeDark') themeDark: boolean = false;
  @Provide('themeSurfaceBg') themeSurfaceBg: number = -1;
  @Provide('themeAccent') themeAccent: number = -1;
  @Provide('pxScale') pxScale: number = 3;
  @Provide('safeTop') safeTop: number = 0;
  @Provide('safeBottom') safeBottom: number = 0;
  @Provide('safeLeft') safeLeft: number = 0;
  @Provide('safeRight') safeRight: number = 0;
  @Provide('viewportWidth') viewportWidth: number = 0;
  @Provide('viewportHeight') viewportHeight: number = 0;
  @Provide('inSheet') inSheet: boolean = false;
  @StorageProp('crossSwiftIsDark') @Watch('onColorModeChange') isDark: boolean = false;
  @StorageProp('crossSwiftSafeTopPx') @Watch('onSafeAreaChange') safeTopPx: number = 0;
  @StorageProp('crossSwiftSafeBottomPx') @Watch('onSafeAreaChange') safeBottomPx: number = 0;
  @StorageProp('crossSwiftSafeLeftPx') @Watch('onSafeAreaChange') safeLeftPx: number = 0;
  @StorageProp('crossSwiftSafeRightPx') @Watch('onSafeAreaChange') safeRightPx: number = 0;
  private mounted: boolean = false;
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
      ? formatArgb(this.themeSurfaceBg, dark ? '#ff09090b' : '#fff1f3f5')
      : (dark ? '#ff09090b' : (this.uiStyle === 'ios' ? '#fff2f2f7' : '#fff1f3f5'));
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
                ? formatArgb(this.themeSurfaceBg, this.themeDark ? '#ff09090b' : '#fff1f3f5')
                : (this.themeDark ? '#ff09090b' : (this.uiStyle === 'ios' ? '#fff2f2f7' : '#fff1f3f5'))))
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
