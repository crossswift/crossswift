// Upstream pinned snapshot: HarmonyOS DevEco Studio OpenHarmony ArkUI SDK
// Source host: mac-mbp (/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets)
// SDK package: oh-uni-package.json apiVersion=26 platformVersion=26.0.0 version=26.0.0.105 releaseType=Release
// Pinned file SHA-256:
//   navigation.d.ts:      de92a1e637e3e73eab032de9b4ccabf9c91ee1249fd78c50ce5a5ae24a3433e0
//   tabs.d.ts:            9eb145220f1d761035dae0fda491739998c75a8c884afe70af6f884865d957b6
//   tab_content.d.ts:     f528a91e29d419abd14466c223e6f45b94749954888db0f1c78f2b22fa025d5d
//   button.d.ts:          67264b47f70a62f400f18ddf97b01b037da5c6817237cd95fe5990926e292d2b
//   toggle.d.ts:          b81b566d457e827634a50030eec0110d11dd675daf81f4cfed67f1d628045dfd
//   list.d.ts:            71e5d7cdc613ab050d3aeba9ad02e5137a2efed5d7627f79e25852aab0792d4f
//   list_item.d.ts:       1ec7b9189e0556a0a01b7bfb70b3256bc4eca38853abae0f0a2203b0ac2733eb
//   list_item_group.d.ts: 714aee27f88833c422d91db3bccd75e36a039d1b333685760c95e0391dc3d99f
//   column.d.ts:          8602818256c6cfdc6c65aa3fd623555734851ddada413c6a96d10efa9a862411
//   row.d.ts:             28cafed6ce7474a22175bb83133955e8618776547c3bd14744e5f60c465bbb1a
//   text.d.ts:            615bccc040f649664b22e110716eb984a913bde4472a64ab0db50896a9425026
//   path.d.ts:            7ea5929586e9b8c6cf5ce8a4143ea63e13cebb2f6d390c9a921a3d2fb2e845e6
//   common.d.ts:          2662a40432b2fa6efcfe387c3bc4bdc79ac9a993de1e415042b37a78d6315614
// @upstream-name openharmony-arkui-sdk
// @upstream-version 26.0.0.105

// ===== common.d.ts =====
declare enum HorizontalAlign {
  Start = 0,
  Center = 1,
  End = 2
}

declare enum VerticalAlign {
  Top = 0,
  Center = 1,
  Bottom = 2
}

declare enum FontWeight {
  Lighter = 0,
  Normal = 1,
  Regular = 2,
  Medium = 3,
  Bold = 4,
  Bolder = 5
}

declare class CommonMethod<T> {
  padding(value: Padding | Length | LocalizedPadding): T;
  width(value: Length): T;
  height(value: Length): T;
  backgroundColor(value: ResourceColor): T;
  borderRadius(value: Length | BorderRadiuses | LocalizedBorderRadiuses): T;
  enabled(value: boolean): T;
  onClick(event: (event: ClickEvent) => void): T;
  attributeModifier(modifier: AttributeModifier<T>): T;
}

declare class CommonShapeMethod<T> extends CommonMethod<T> {
  fill(value: ResourceColor): T;
  stroke(value: ResourceColor): T;
  strokeWidth(value: Length): T;
}

// ===== navigation.d.ts =====
declare enum NavigationMode {
  Stack = 0,
  Split = 1,
  Auto = 2
}

declare enum NavigationTitleMode {
  Free = 0,
  Full = 1,
  Mini = 2
}

interface NavigationInterface {
  (): NavigationAttribute;
  (pathInfos: NavPathStack): NavigationAttribute;
}

declare class NavigationAttribute extends CommonMethod<NavigationAttribute> {
  mode(value: NavigationMode): NavigationAttribute;
  title(value: ResourceStr | CustomBuilder | NavigationCommonTitle | NavigationCustomTitle, options?: NavigationTitleOptions): NavigationAttribute;
  titleMode(value: NavigationTitleMode): NavigationAttribute;
  menus(value: Array<NavigationMenuItem> | CustomBuilder): NavigationAttribute;
  hideBackButton(value: boolean): NavigationAttribute;
}

// ===== tabs.d.ts =====
declare enum BarPosition {
  Start = 0,
  End = 1
}

declare interface TabsOptions {
  barPosition?: BarPosition;
  index?: number;
  controller?: TabsController;
}

interface TabsInterface {
  (options?: TabsOptions): TabsAttribute;
}

declare class TabsAttribute extends CommonMethod<TabsAttribute> {
  barPosition(value: BarPosition): TabsAttribute;
  vertical(value: boolean): TabsAttribute;
  scrollable(value: boolean): TabsAttribute;
  onChange(event: Callback<number>): TabsAttribute;
}

// ===== tab_content.d.ts =====
declare interface TabBarOptions {
  icon?: string | Resource;
  text?: string | Resource;
}

interface TabContentInterface {
  (): TabContentAttribute;
}

declare class TabContentAttribute extends CommonMethod<TabContentAttribute> {
  tabBar(options: string | Resource | CustomBuilder | TabBarOptions): TabContentAttribute;
}

// ===== button.d.ts =====
declare enum ButtonType {
  Capsule = 0,
  Circle = 1,
  Normal = 2,
  ROUNDED_RECTANGLE = 3
}

declare enum ButtonStyleMode {
  NORMAL = 0,
  EMPHASIZED = 1,
  TEXTUAL = 2
}

declare interface ButtonOptions {
  type?: ButtonType;
  stateEffect?: boolean;
  buttonStyle?: ButtonStyleMode;
}

interface ButtonInterface {
  (): ButtonAttribute;
  (options: ButtonOptions): ButtonAttribute;
  (label: ResourceStr, options?: ButtonOptions): ButtonAttribute;
}

declare class ButtonAttribute extends CommonMethod<ButtonAttribute> {
  type(value: ButtonType): ButtonAttribute;
  stateEffect(value: boolean): ButtonAttribute;
  buttonStyle(value: ButtonStyleMode): ButtonAttribute;
  fontColor(value: ResourceColor): ButtonAttribute;
  fontSize(value: Length): ButtonAttribute;
  fontWeight(value: number | FontWeight | string): ButtonAttribute;
}

// ===== toggle.d.ts =====
declare enum ToggleType {
  Checkbox = 0,
  Switch = 1,
  Button = 2
}

declare interface ToggleOptions {
  type: ToggleType;
  isOn?: boolean;
}

interface ToggleInterface {
  (options: ToggleOptions): ToggleAttribute;
}

declare class ToggleAttribute extends CommonMethod<ToggleAttribute> {
  onChange(callback: (isOn: boolean) => void): ToggleAttribute;
  selectedColor(value: ResourceColor): ToggleAttribute;
  switchPointColor(color: ResourceColor): ToggleAttribute;
}

// ===== list.d.ts =====
declare interface ListOptions {
  initialIndex?: number;
  space?: number | string;
  scroller?: Scroller;
}

interface ListInterface {
  (options?: ListOptions): ListAttribute;
}

declare class ListAttribute extends CommonMethod<ListAttribute> {
  listDirection(value: Axis): ListAttribute;
  divider(value: ListDividerOptions | null): ListAttribute;
}

// ===== list_item_group.d.ts =====
declare enum ListItemGroupStyle {
  NONE = 0,
  CARD = 1
}

declare interface ListItemGroupOptions {
  header?: CustomBuilder;
  footer?: CustomBuilder;
  space?: number | string;
  style?: ListItemGroupStyle;
}

interface ListItemGroupInterface {
  (options?: ListItemGroupOptions): ListItemGroupAttribute;
}

declare class ListItemGroupAttribute extends CommonMethod<ListItemGroupAttribute> {
  divider(value: ListDividerOptions | null): ListItemGroupAttribute;
}

// ===== list_item.d.ts =====
declare enum ListItemStyle {
  NONE = 0,
  CARD = 1
}

declare interface ListItemOptions {
  style?: ListItemStyle;
}

interface ListItemInterface {
  (value?: ListItemOptions): ListItemAttribute;
}

declare class ListItemAttribute extends CommonMethod<ListItemAttribute> {
  selectable(value: boolean): ListItemAttribute;
  selected(value: boolean): ListItemAttribute;
}

// ===== column.d.ts =====
declare interface ColumnOptions {
  space?: string | number;
}

interface ColumnInterface {
  (options?: ColumnOptions): ColumnAttribute;
}

declare class ColumnAttribute extends CommonMethod<ColumnAttribute> {
  alignItems(value: HorizontalAlign): ColumnAttribute;
  justifyContent(value: FlexAlign): ColumnAttribute;
}

// ===== row.d.ts =====
declare interface RowOptions {
  space?: string | number;
}

interface RowInterface {
  (options?: RowOptions): RowAttribute;
}

declare class RowAttribute extends CommonMethod<RowAttribute> {
  alignItems(value: VerticalAlign): RowAttribute;
  justifyContent(value: FlexAlign): RowAttribute;
}

// ===== text.d.ts =====
interface TextInterface {
  (content?: string | Resource, value?: TextOptions): TextAttribute;
}

declare class TextAttribute extends CommonMethod<TextAttribute> {
  fontColor(value: ResourceColor): TextAttribute;
  fontSize(value: number | string | Resource): TextAttribute;
  fontWeight(value: number | FontWeight | ResourceStr): TextAttribute;
  maxLines(value: number): TextAttribute;
  textAlign(value: TextAlign): TextAttribute;
}

// ===== path.d.ts =====
declare interface PathOptions {
  width?: Length;
  height?: Length;
  commands?: ResourceStr;
}

interface PathInterface {
  (options?: PathOptions): PathAttribute;
}

declare class PathAttribute extends CommonShapeMethod<PathAttribute> {
  commands(value: ResourceStr): PathAttribute;
}
