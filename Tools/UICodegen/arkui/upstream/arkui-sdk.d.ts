// Upstream pinned snapshot: HarmonyOS DevEco Studio OpenHarmony ArkUI SDK
// Source host: mac-mbp (/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets)
// SDK package: oh-uni-package.json apiVersion=26 platformVersion=26.0.0 version=26.0.0.105 releaseType=Release
// Pinned file SHA-256:
//   text_area.d.ts:                       a0f6ef26a0fd23933df202535ae392af305cff5cadfc36285101e0525abebbb4
//   flex.d.ts:                            bbe78ba993bd275441b71d651dfc1534b38523789e0e8fa6364fabafc4b0d8cf
//   navigation.d.ts:                      de92a1e637e3e73eab032de9b4ccabf9c91ee1249fd78c50ce5a5ae24a3433e0
//   tabs.d.ts:                            9eb145220f1d761035dae0fda491739998c75a8c884afe70af6f884865d957b6
//   tab_content.d.ts:                     f528a91e29d419abd14466c223e6f45b94749954888db0f1c78f2b22fa025d5d
//   button.d.ts:                          67264b47f70a62f400f18ddf97b01b037da5c6817237cd95fe5990926e292d2b
//   toggle.d.ts:                          b81b566d457e827634a50030eec0110d11dd675daf81f4cfed67f1d628045dfd
//   list.d.ts:                            71e5d7cdc613ab050d3aeba9ad02e5137a2efed5d7627f79e25852aab0792d4f
//   list_item.d.ts:                       1ec7b9189e0556a0a01b7bfb70b3256bc4eca38853abae0f0a2203b0ac2733eb
//   list_item_group.d.ts:                 714aee27f88833c422d91db3bccd75e36a039d1b333685760c95e0391dc3d99f
//   column.d.ts:                          8602818256c6cfdc6c65aa3fd623555734851ddada413c6a96d10efa9a862411
//   row.d.ts:                             28cafed6ce7474a22175bb83133955e8618776547c3bd14744e5f60c465bbb1a
//   text.d.ts:                            615bccc040f649664b22e110716eb984a913bde4472a64ab0db50896a9425026
//   path.d.ts:                            7ea5929586e9b8c6cf5ce8a4143ea63e13cebb2f6d390c9a921a3d2fb2e845e6
//   common.d.ts:                          2662a40432b2fa6efcfe387c3bc4bdc79ac9a993de1e415042b37a78d6315614
//   with_theme.d.ts:                      9a63f834495e3101970523a48e83089ab0bab09beb6f023eb55ec3e1d47267a2
//   @ohos.arkui.theme.d.ts:               d7ffbfa0c543ed20d74d77369e9491287317de55df21fc8bb87afd8688c000ca
//   stack.d.ts:                           3739288cfc3b48340ff599c564a8fc166c584f59b1ff7d0145389fd781fe0352
//   blank.d.ts:                           188cde1b8f7afded124bc3d2ba74f7c991186181fa27010b8224dc2e5549da1f
//   divider.d.ts:                         ca3db5cd21a7f91a721ac8dd80fcf570b8b95639f70cc4d003fec489cbeeb50c
//   progress.d.ts:                        a0d7768996397350c90004d3b04492978da780c1df50e725bbb5ebdea2c93bd6
//   loading_progress.d.ts:                adfd30fb489b57a592f0a217899b361aee60e1e27de542323d25a8e91dfc034f
//   badge.d.ts:                           03bb8750409bcdb722bed604560dc4f14de5921155689865239654e263d237ac
//   grid.d.ts:                            7150f3d24555abdd051a6a1c9e4a06caa81ebfdbb78747d3abd243d7783cbced
//   gridItem.d.ts:                        276e9fbbb487580b241dc21092af814a89ffcc83542ea0ff2ce8227b944a625c
//   checkbox.d.ts:                        a6a3cefb2196456de91386968286b6c6a6f2e5113baa9a729fb148f391871936
//   radio.d.ts:                           9242bd813378f92841e21b0eff1552a5b97ccb2102b07bf25e4e37c4cef4e2e1
//   slider.d.ts:                          84fdb25ead7c07ed588a79f3c9afa752b318e0b54a29358cd1033379cd4dd244
//   text_input.d.ts:                      a293ba14430404d37191f8edc84f9d87da163df933cb7d11d3e1aa93d92cbec9
//   search.d.ts:                          7540057ef4820724b53cc8a7bb92c1f6a1551dcd24dc526e8fd5b96de3824e14
//   select.d.ts:                          0c0d77264225b15748ca40426de16012fc75b7245d9dae5e48712ec26c383a3f
//   date_picker.d.ts:                     acd988b29061e67f91810ed9a9d39043fa02c4d11f9d52fdbb7694e3de3030c2
//   alert_dialog.d.ts:                    3b9af6d986e312658afea020899b34e12b373dc8c5e946316191b8c5223b58a9
//   action_sheet.d.ts:                    1943ca04ac5c0857c2e7b800fb93369d095260a37dae832d49778c702641808c
//   refresh.d.ts:                         0816a4bba148c127fe3f34bfaed2ff36ccdc6e333fc7a607ad2018b4f1bbc7ad
//   @ohos.arkui.advanced.Chip.d.ets:      0b9d7c986687dcd48343abbcf5e0ac428ff557eb150b99feb521f59db3780162
//   @ohos.arkui.advanced.SegmentButton.d.ets: 74d8400ec3a1e9691d4602d099525b841d2a5571227ba7cc683434026088382f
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

declare enum Alignment {
  TopStart = 0,
  Top = 1,
  TopEnd = 2,
  Start = 3,
  Center = 4,
  End = 5,
  BottomStart = 6,
  Bottom = 7,
  BottomEnd = 8
}

declare enum FontWeight {
  Lighter = 0,
  Normal = 1,
  Regular = 2,
  Medium = 3,
  Bold = 4,
  Bolder = 5
}

declare enum SheetSize {
  MEDIUM = 0,
  LARGE = 1,
  FIT_CONTENT = 2
}

declare enum ThemeColorMode {
  SYSTEM = 0,
  LIGHT = 1,
  DARK = 2
}

declare interface SheetOptions {
  height?: SheetSize | Length;
  dragBar?: boolean;
  detents?: Array<SheetSize | Length>;
  title?: SheetTitleOptions | CustomBuilder;
  onDisappear?: Callback<void>;
}

declare class CommonMethod<T> {
  padding(value: Padding | Length | LocalizedPadding): T;
  width(value: Length): T;
  aspectRatio(value: number): T;
  height(value: Length): T;
  backgroundColor(value: ResourceColor): T;
  borderRadius(value: Length | BorderRadiuses | LocalizedBorderRadiuses): T;
  border(value: BorderOptions): T;
  opacity(value: number | Resource): T;
  layoutWeight(value: number | string): T;
  bindSheet(isShow: boolean, builder: CustomBuilder, options?: SheetOptions): T;
  enabled(value: boolean): T;
  onClick(event: (event: ClickEvent) => void): T;
  onAreaChange(event: (oldValue: Area, newValue: Area) => void): T;
  attributeModifier(modifier: AttributeModifier<T>): T;
}

declare class CommonShapeMethod<T> extends CommonMethod<T> {
  fill(value: ResourceColor): T;
  stroke(value: ResourceColor): T;
  strokeWidth(value: Length): T;
}

// ===== with_theme.d.ts + @ohos.arkui.theme.d.ts =====
declare interface Colors {
  brand: ResourceColor;
  warning: ResourceColor;
  alert: ResourceColor;
  confirm: ResourceColor;
  fontPrimary: ResourceColor;
  fontSecondary: ResourceColor;
  fontTertiary: ResourceColor;
  fontEmphasize: ResourceColor;
  fontOnPrimary: ResourceColor;
  iconPrimary: ResourceColor;
  iconSecondary: ResourceColor;
  iconEmphasize: ResourceColor;
  iconOnPrimary: ResourceColor;
  backgroundPrimary: ResourceColor;
  backgroundSecondary: ResourceColor;
  backgroundTertiary: ResourceColor;
  compBackgroundPrimary: ResourceColor;
  compBackgroundSecondary: ResourceColor;
  compBackgroundTertiary: ResourceColor;
  compDivider: ResourceColor;
}

declare interface WithThemeOptions {
  theme?: CustomTheme;
  colorMode?: ThemeColorMode;
}

interface WithThemeInterface {
  (options: WithThemeOptions): WithThemeAttribute;
}

declare class WithThemeAttribute {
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

declare interface SwipeActionOptions {
  start?: CustomBuilder | SwipeActionItem;
  end?: CustomBuilder | SwipeActionItem;
}

declare class ListItemAttribute extends CommonMethod<ListItemAttribute> {
  selectable(value: boolean): ListItemAttribute;
  selected(value: boolean): ListItemAttribute;
  swipeAction(value: SwipeActionOptions): ListItemAttribute;
}

// ===== refresh.d.ts =====
declare interface RefreshOptions {
  refreshing: boolean;
  promptText?: ResourceStr;
}

interface RefreshInterface {
  (value: RefreshOptions): RefreshAttribute;
}

declare class RefreshAttribute extends CommonMethod<RefreshAttribute> {
  onRefreshing(callback: () => void): RefreshAttribute;
}

// ===== stack.d.ts =====
declare interface StackOptions {
  alignContent?: Alignment;
}

interface StackInterface {
  (options?: StackOptions): StackAttribute;
}

declare class StackAttribute extends CommonMethod<StackAttribute> {
  alignContent(value: Alignment): StackAttribute;
}

// ===== blank.d.ts =====
interface BlankInterface {
  (min?: number | string): BlankAttribute;
}

declare class BlankAttribute extends CommonMethod<BlankAttribute> {
  color(value: ResourceColor): BlankAttribute;
}

// ===== divider.d.ts =====
interface DividerInterface {
  (): DividerAttribute;
}

declare class DividerAttribute extends CommonMethod<DividerAttribute> {
  vertical(value: boolean): DividerAttribute;
  color(value: ResourceColor): DividerAttribute;
  strokeWidth(value: number | string): DividerAttribute;
}

// ===== progress.d.ts =====
declare enum ProgressType {
  Linear = 0,
  Ring = 1,
  Eclipse = 2,
  ScaleRing = 3,
  Capsule = 4
}

declare interface ProgressOptions {
  value: number;
  total?: number;
  type?: ProgressType;
}

interface ProgressInterface {
  (options: ProgressOptions): ProgressAttribute;
}

declare class ProgressAttribute extends CommonMethod<ProgressAttribute> {
  value(value: number): ProgressAttribute;
  color(value: ResourceColor): ProgressAttribute;
}

// ===== loading_progress.d.ts =====
interface LoadingProgressInterface {
  (): LoadingProgressAttribute;
}

declare class LoadingProgressAttribute extends CommonMethod<LoadingProgressAttribute> {
  color(value: ResourceColor): LoadingProgressAttribute;
  enableLoading(value: boolean): LoadingProgressAttribute;
}

// ===== badge.d.ts =====
declare enum BadgePosition {
  RightTop = 0,
  Right = 1,
  Left = 2
}

declare interface BadgeStyle {
  color?: ResourceColor;
  fontSize?: number | ResourceStr;
  badgeSize?: number | ResourceStr;
  badgeColor?: ResourceColor;
}

declare interface BadgeParam {
  position?: BadgePosition;
  count?: number;
  maxCount?: number;
  value?: ResourceStr;
  style: BadgeStyle;
}

interface BadgeInterface {
  (value: BadgeParam): BadgeAttribute;
}

declare class BadgeAttribute extends CommonMethod<BadgeAttribute> {
}

// ===== @ohos.arkui.advanced.Chip.d.ets =====
declare interface ChipLabelOptions {
  text: string;
}

declare interface ChipOptions {
  label: ChipLabelOptions;
  allowClose?: boolean;
  enabled?: boolean;
  activated?: boolean;
  onClose?: Callback<void>;
  onClicked?: Callback<void>;
}

interface ChipInterface {
  (options: ChipOptions): ChipAttribute;
}

declare class ChipAttribute extends CommonMethod<ChipAttribute> {
}

// ===== grid.d.ts + gridItem.d.ts =====
interface GridInterface {
  (scroller?: Scroller): GridAttribute;
}

declare class GridAttribute extends CommonMethod<GridAttribute> {
  columnsTemplate(value: string): GridAttribute;
  rowsTemplate(value: string): GridAttribute;
  columnsGap(value: Length): GridAttribute;
  rowsGap(value: Length): GridAttribute;
}

interface GridItemInterface {
  (): GridItemAttribute;
}

declare class GridItemAttribute extends CommonMethod<GridItemAttribute> {
  rowStart(value: number): GridItemAttribute;
  rowEnd(value: number): GridItemAttribute;
  columnStart(value: number): GridItemAttribute;
  columnEnd(value: number): GridItemAttribute;
}

// ===== checkbox.d.ts =====
declare interface CheckboxOptions {
  name?: string;
  group?: string;
}

interface CheckboxInterface {
  (options?: CheckboxOptions): CheckboxAttribute;
}

declare class CheckboxAttribute extends CommonMethod<CheckboxAttribute> {
  select(value: boolean): CheckboxAttribute;
  selectedColor(value: ResourceColor): CheckboxAttribute;
  onChange(callback: (value: boolean) => void): CheckboxAttribute;
}

// ===== radio.d.ts =====
declare interface RadioOptions {
  group: string;
  value: string;
}

interface RadioInterface {
  (options: RadioOptions): RadioAttribute;
}

declare class RadioAttribute extends CommonMethod<RadioAttribute> {
  checked(value: boolean): RadioAttribute;
  onChange(callback: (isChecked: boolean) => void): RadioAttribute;
}

// ===== slider.d.ts =====
declare interface SliderOptions {
  value?: number;
  min?: number;
  max?: number;
  step?: number;
}

interface SliderInterface {
  (options?: SliderOptions): SliderAttribute;
}

declare class SliderAttribute extends CommonMethod<SliderAttribute> {
  onChange(callback: (value: number, mode: SliderChangeMode) => void): SliderAttribute;
}

// ===== text_input.d.ts =====
declare enum InputType {
  Normal = 0,
  Number = 1,
  PhoneNumber = 2,
  Email = 3,
  Password = 4
}

declare enum EnterKeyType {
  Go = 2,
  Search = 3,
  Send = 4,
  Next = 5,
  Done = 6
}

declare interface FlexOptions {
  wrap?: FlexWrap;
  space?: FlexSpaceOptions;
}
interface FlexInterface {
  (value?: FlexOptions): FlexAttribute;
}
declare class FlexAttribute extends CommonMethod<FlexAttribute> {
}

declare interface TextAreaOptions {
  text?: ResourceStr;
  placeholder?: ResourceStr;
  controller?: TextAreaController;
}
interface TextAreaInterface {
  (value?: TextAreaOptions): TextAreaAttribute;
}
declare class TextAreaAttribute extends CommonMethod<TextAreaAttribute> {
  maxLines(value: number): TextAreaAttribute;
  onChange(callback: EditableTextOnChangeCallback): TextAreaAttribute;
}

declare interface TextInputOptions {
  placeholder?: ResourceStr;
  text?: ResourceStr;
}

interface TextInputInterface {
  (value?: TextInputOptions): TextInputAttribute;
}

declare class TextInputAttribute extends CommonMethod<TextInputAttribute> {
  type(value: InputType): TextInputAttribute;
  enterKeyType(value: EnterKeyType): TextInputAttribute;
  showError(value?: ResourceStr): TextInputAttribute;
  onChange(callback: EditableTextOnChangeCallback): TextInputAttribute;
  onSubmit(callback: OnSubmitCallback): TextInputAttribute;
}

// ===== search.d.ts =====
declare interface SearchOptions {
  value?: ResourceStr;
  placeholder?: ResourceStr;
}

interface SearchInterface {
  (options?: SearchOptions): SearchAttribute;
}

declare class SearchAttribute extends CommonMethod<SearchAttribute> {
  onChange(callback: EditableTextOnChangeCallback): SearchAttribute;
  onSubmit(callback: Callback<string>): SearchAttribute;
}

// ===== @ohos.arkui.advanced.SegmentButton.d.ets =====
declare interface SegmentButtonOptions {
  buttons: Array<string>;
  selectedIndexes: Array<number>;
  onItemClicked?: Callback<number>;
}

interface SegmentButtonInterface {
  (options: SegmentButtonOptions): SegmentButtonAttribute;
}

declare class SegmentButtonAttribute extends CommonMethod<SegmentButtonAttribute> {
}

// ===== select.d.ts =====
declare interface SelectOption {
  value: ResourceStr;
}

interface SelectInterface {
  (options: Array<SelectOption>): SelectAttribute;
}

declare class SelectAttribute extends CommonMethod<SelectAttribute> {
  selected(value: number): SelectAttribute;
  value(value: ResourceStr): SelectAttribute;
  onSelect(callback: (index: number, value: string) => void): SelectAttribute;
}

// ===== date_picker.d.ts =====
declare interface DatePickerOptions {
  start?: Date;
  end?: Date;
  selected?: Date;
}

interface DatePickerInterface {
  (options?: DatePickerOptions): DatePickerAttribute;
}

declare class DatePickerAttribute extends CommonMethod<DatePickerAttribute> {
  onDateChange(callback: Callback<Date>): DatePickerAttribute;
}

// ===== alert_dialog.d.ts =====
declare interface AlertDialogParam {
  title?: ResourceStr;
  message: ResourceStr;
  confirm?: AlertDialogButtonBaseOptions;
  primaryButton?: AlertDialogButtonBaseOptions;
  secondaryButton?: AlertDialogButtonBaseOptions;
  cancel?: VoidCallback;
}

interface AlertDialogInterface {
  (options: AlertDialogParam): AlertDialogAttribute;
}

declare class AlertDialogAttribute extends CommonMethod<AlertDialogAttribute> {
}

// ===== action_sheet.d.ts =====
declare interface ActionSheetOptions {
  title: ResourceStr;
  message: ResourceStr;
  sheets: Array<SheetInfo>;
  confirm?: ActionSheetButtonOptions;
  cancel?: VoidCallback;
}

interface ActionSheetInterface {
  (options: ActionSheetOptions): ActionSheetAttribute;
}

declare class ActionSheetAttribute extends CommonMethod<ActionSheetAttribute> {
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
