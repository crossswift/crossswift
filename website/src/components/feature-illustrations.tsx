import type { BrandIcon } from './illustration-primitives'
import {
  accentBlue,
  accentGreen,
  accentOrange,
  bg,
  border,
  BrandMark,
  CheckBadge,
  CircleShadow,
  Code,
  CodeGlyph,
  fg,
  FileGlyph,
  Flow,
  GlobeGlyph,
  HammerGlyph,
  IllustrationFrame,
  Label,
  LaptopGlyph,
  LayersGlyph,
  muted,
  mutedFg,
  primary,
  round2,
  SmartphoneGlyph,
  SoftShadow,
  ZapGlyph,
} from './illustration-primitives'

/* ------------------------------------------------------------------ */
/*  1. Cross-platform targets — one SwiftUI hub radiating native      */
/*  target pills for Windows, Linux, WebAssembly, Android, HarmonyOS, */
/*  macOS, and iOS.                                                    */
/* ------------------------------------------------------------------ */

export function NativeTargetsIllustration({ className }: { className?: string }) {
  const hub = { cx: 360, cy: 262 }
  const targets: { label: string; icon: BrandIcon | 'wasm' }[] = [
    { label: 'Windows · WinUI 3', icon: 'windows' },
    { label: 'Linux · GTK 4', icon: 'linux' },
    { label: 'WebAssembly', icon: 'wasm' },
    { label: 'Android · Compose', icon: 'android' },
    { label: 'HarmonyOS · ArkUI', icon: 'harmonyos' },
    { label: 'macOS · Apple SDK', icon: 'apple' },
    { label: 'iOS · Apple SDK', icon: 'apple' },
  ]
  const pills = targets.map((target, i) => {
    const angle = (Math.PI * 2 * i) / targets.length - Math.PI / 2
    return {
      ...target,
      cx: round2(hub.cx + Math.cos(angle) * 224),
      cy: round2(hub.cy + Math.sin(angle) * 182),
      w: Math.max(122, 46 + target.label.length * 6.5),
    }
  })

  return (
    <IllustrationFrame className={className}>
      <g
        fill="none"
        stroke={primary}
        strokeOpacity={0.35}
        strokeWidth={2}
        strokeDasharray="3 7"
        strokeLinecap="round"
      >
        {pills.map(pill => (
          <line key={pill.label} x1={hub.cx} y1={hub.cy} x2={pill.cx} y2={pill.cy} />
        ))}
      </g>

      <circle
        cx={hub.cx}
        cy={hub.cy}
        r={60}
        fill="none"
        stroke={primary}
        strokeOpacity={0.15}
        strokeWidth={1.5}
      />
      <CircleShadow cx={hub.cx} cy={hub.cy} r={52} />
      <circle cx={hub.cx} cy={hub.cy} r={52} fill={bg} stroke={border} />
      <LayersGlyph cx={hub.cx} cy={hub.cy - 6} scale={1.7} stroke={primary} strokeWidth={2.4} />
      <Label x={hub.cx} y={hub.cy + 28} size={11} opacity={0.85}>
        SwiftUI
      </Label>

      {pills.map(pill => {
        const x = pill.cx - pill.w / 2
        return (
          <g key={pill.label}>
            <rect
              x={x}
              y={pill.cy - 16}
              width={pill.w}
              height={32}
              rx={16}
              fill={bg}
              stroke={border}
            />
            {pill.icon === 'wasm' ? (
              <GlobeGlyph cx={x + 18} cy={pill.cy} scale={0.7} />
            ) : (
              <BrandMark icon={pill.icon} cx={x + 18} cy={pill.cy} scale={0.68} />
            )}
            <Label x={x + 32} y={pill.cy + 4} size={11} anchor="start" opacity={0.85}>
              {pill.label}
            </Label>
          </g>
        )
      })}

      <circle cx={126} cy={126} r={46} fill={primary} fillOpacity={0.06} />
      <circle cx={596} cy={406} r={56} fill={primary} fillOpacity={0.05} />
    </IllustrationFrame>
  )
}

/* ------------------------------------------------------------------ */
/*  2. Drop-in Xcode projects — .xcodeproj, .xcassets, .xcstrings     */
/*  compiled by crossxcodebuild into native platform outputs.          */
/* ------------------------------------------------------------------ */

export function XcodebuildCliIllustration({ className }: { className?: string }) {
  const inputs = [
    { cy: 136, name: 'App.xcodeproj' },
    { cy: 260, name: 'Assets.xcassets' },
    { cy: 384, name: 'Localizable.xcstrings' },
  ]
  const hub = { cx: 348, cy: 260, r: 32 }
  const outputs: { cy: number; icon: BrandIcon | 'wasm'; label: string }[] = [
    { cy: 96, icon: 'windows', label: 'App.exe' },
    { cy: 178, icon: 'linux', label: 'GTK 4 App' },
    { cy: 260, icon: 'wasm', label: 'Wasm Site' },
    { cy: 342, icon: 'android', label: 'App.apk' },
    { cy: 424, icon: 'harmonyos', label: 'App.hap' },
  ]

  return (
    <IllustrationFrame className={className}>
      <g>
        <Flow d="M244 136 C 284 146, 306 232, 326 246" />
        <Flow d="M244 260 H 316" />
        <Flow d="M244 384 C 284 374, 306 288, 326 274" />
        <Flow d="M370 244 C 434 214, 488 126, 540 104" />
        <Flow d="M374 252 C 440 234, 486 194, 540 186" />
        <Flow d="M380 260 H 540" />
        <Flow d="M374 268 C 440 286, 486 326, 540 334" />
        <Flow d="M370 276 C 434 306, 488 394, 540 416" />
      </g>
      <CheckBadge cx={454} cy={260} />

      {inputs.map(file => (
        <g key={file.name}>
          <SoftShadow x={76} y={file.cy - 22} w={168} h={44} rx={12} />
          <rect
            x={76}
            y={file.cy - 22}
            width={168}
            height={44}
            rx={12}
            fill={bg}
            stroke={border}
          />
          <FileGlyph cx={98} cy={file.cy} scale={0.8} />
          <Code x={114} y={file.cy + 3.5} size={9.5} opacity={0.8}>
            {file.name}
          </Code>
        </g>
      ))}

      <circle
        cx={hub.cx}
        cy={hub.cy}
        r={hub.r + 8}
        fill="none"
        stroke={primary}
        strokeOpacity={0.15}
        strokeWidth={1.5}
      />
      <CircleShadow cx={hub.cx} cy={hub.cy} r={hub.r} />
      <circle cx={hub.cx} cy={hub.cy} r={hub.r} fill={bg} stroke={border} />
      <HammerGlyph cx={hub.cx} cy={hub.cy} scale={1.15} stroke={primary} strokeWidth={2.2} />
      <Code x={hub.cx} y={hub.cy + 56} size={10} fill={mutedFg} anchor="middle">
        crossxcodebuild
      </Code>

      {outputs.map(node => (
        <g key={node.label}>
          <CircleShadow cx={572} cy={node.cy} r={29} />
          <circle cx={572} cy={node.cy} r={29} fill={bg} stroke={border} />
          {node.icon === 'wasm' ? (
            <GlobeGlyph cx={572} cy={node.cy} scale={1.05} />
          ) : (
            <BrandMark icon={node.icon} cx={572} cy={node.cy} scale={1.05} />
          )}
          <Label x={572} y={node.cy + 43} size={10} fill={mutedFg} weight={500}>
            {node.label}
          </Label>
        </g>
      ))}

      <circle cx={406} cy={88} r={40} fill={primary} fillOpacity={0.06} />
      <circle cx={148} cy={454} r={46} fill={primary} fillOpacity={0.05} />
    </IllustrationFrame>
  )
}

/* ------------------------------------------------------------------ */
/*  3. UI Frameworks — SwiftUI, SwiftCompose, and SwiftArkUI          */
/*  coexisting in one Swift project via CrossXcodeBuild.              */
/* ------------------------------------------------------------------ */

export function UiFrameworksIllustration({ className }: { className?: string }) {
  const frameworks: {
    x: number
    title: string
    detail: string
    badge: string
    color: string
    icon: React.ReactNode
  }[] = [
    {
      x: 56,
      title: 'SwiftUI',
      detail: 'iOS · macOS 27',
      badge: 'All Targets',
      color: accentOrange,
      icon: <LayersGlyph cx={98} cy={240} scale={0.95} stroke={accentOrange} />,
    },
    {
      x: 278,
      title: 'SwiftCompose',
      detail: 'Material 3 · JNI',
      badge: 'Android',
      color: accentGreen,
      icon: <BrandMark icon="android" cx={320} cy={240} scale={0.95} fill={accentGreen} />,
    },
    {
      x: 500,
      title: 'SwiftArkUI',
      detail: 'ArkUI · N-API',
      badge: 'HarmonyOS',
      color: accentBlue,
      icon: <BrandMark icon="harmonyos" cx={542} cy={240} scale={0.95} fill={accentBlue} />,
    },
  ]

  return (
    <IllustrationFrame className={className}>
      {/* command pill */}
      <SoftShadow x={144} y={56} w={432} h={46} rx={13} />
      <rect x={144} y={56} width={432} height={46} rx={13} fill={bg} stroke={border} />
      <path
        d="M166 72 l8 7 -8 7"
        fill="none"
        stroke={primary}
        strokeWidth={2.4}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <Code x={186} y={83.5} size={11.5} opacity={0.9}>
        <tspan>crossxcodebuild </tspan>
        <tspan fill={primary}>-destination platform=Android</tspan>
      </Code>

      <Flow d="M360 102 V 176" />
      <Flow d="M224 240 H 278" />
      <Flow d="M446 240 H 500" />

      {frameworks.map(fw => (
        <g key={fw.title}>
          <SoftShadow x={fw.x} y={176} w={168} h={128} rx={16} />
          <rect x={fw.x} y={176} width={168} height={128} rx={16} fill={bg} stroke={border} />
          <circle cx={fw.x + 42} cy={240} r={22} fill={bg} stroke={border} />
          {fw.icon}
          <Label x={fw.x + 74} y={236} size={12} anchor="start" opacity={0.9}>
            {fw.title}
          </Label>
          <Code x={fw.x + 74} y={254} size={9} fill={mutedFg} opacity={0.9}>
            {fw.detail}
          </Code>
          <rect
            x={fw.x + 18}
            y={278}
            width={132}
            height={16}
            rx={8}
            fill={muted}
          />
          <Label x={fw.x + 84} y={289} size={9} fill={mutedFg} weight={500}>
            {fw.badge}
          </Label>
          <circle cx={fw.x + 148} cy={196} r={5} fill={fw.color} />
        </g>
      ))}

      {/* shared bridge bar */}
      <SoftShadow x={110} y={356} w={500} h={62} rx={14} />
      <rect x={110} y={356} width={500} height={62} rx={14} fill={bg} stroke={border} />
      <Label x={360} y={383} size={12.5} opacity={0.9}>
        Shared CrossUIBridge &amp; CrossSwiftUIRuntime
      </Label>
      <Code x={360} y={403} size={10} fill={mutedFg} anchor="middle">
        NodeID identity · state &amp; @Observable tracking · event encoding
      </Code>

      <Flow d="M140 304 V 356" />
      <Flow d="M360 304 V 356" />
      <Flow d="M584 304 V 356" />

      <circle cx={636} cy={104} r={46} fill={primary} fillOpacity={0.06} />
      <circle cx={96} cy={468} r={42} fill={primary} fillOpacity={0.05} />
    </IllustrationFrame>
  )
}

/* ------------------------------------------------------------------ */
/*  4. Apple framework shims — SwiftUI, AppKit, UIKit, Combine,       */
/*  CryptoKit, Security, Foundation feeding Desktop, Web, and Mobile. */
/* ------------------------------------------------------------------ */

export function AppleShimsIllustration({ className }: { className?: string }) {
  const imports: { keyword: string; module: string }[] = [
    { keyword: 'import', module: 'SwiftUI' },
    { keyword: 'import', module: 'AppKit' },
    { keyword: 'import', module: 'UIKit' },
    { keyword: 'import', module: 'Foundation' },
    { keyword: 'import', module: 'Combine' },
    { keyword: 'import', module: 'CoreGraphics' },
    { keyword: 'import', module: 'CryptoKit' },
    { keyword: 'import', module: 'Security' },
    { keyword: 'import', module: 'UniformTypeIdentifiers' },
  ]
  const runtimes: { cy: number; label: string; icon: React.ReactNode }[] = [
    { cy: 128, label: 'Desktop (Win / Linux)', icon: <LaptopGlyph cx={560} cy={128} scale={1.2} /> },
    { cy: 260, label: 'Browser (Wasm)', icon: <GlobeGlyph cx={560} cy={260} scale={1.2} /> },
    { cy: 392, label: 'Mobile (Android / OHOS)', icon: <SmartphoneGlyph cx={560} cy={392} scale={1.2} /> },
  ]

  return (
    <IllustrationFrame className={className}>
      <Flow d="M368 210 C 440 190, 470 150, 532 132" />
      <Flow d="M368 260 H 534" />
      <Flow d="M368 310 C 440 330, 470 370, 532 388" />
      <CheckBadge cx={446} cy={260} />

      <SoftShadow x={92} y={76} w={276} h={368} rx={16} />
      <rect x={92} y={76} width={276} height={368} rx={16} fill={bg} stroke={border} />
      <CodeGlyph cx={120} cy={112} scale={0.9} stroke={primary} />
      <Code x={140} y={116} size={11.5} opacity={0.85}>
        AppleShims · 49 modules
      </Code>
      <line x1={114} y1={142} x2={346} y2={142} stroke={border} />

      {imports.map((line, i) => (
        <Code key={line.module} x={122} y={174 + i * 28} size={11}>
          <tspan fill={accentOrange} fillOpacity={0.95}>
            {line.keyword}
          </tspan>
          <tspan fill={fg} fillOpacity={0.78}>{` ${line.module}`}</tspan>
        </Code>
      ))}

      {runtimes.map(rt => (
        <g key={rt.label}>
          <CircleShadow cx={560} cy={rt.cy} r={34} />
          <circle cx={560} cy={rt.cy} r={34} fill={bg} stroke={border} />
          {rt.icon}
          <Label x={560} y={rt.cy + 50} size={10} fill={mutedFg} weight={500}>
            {rt.label}
          </Label>
        </g>
      ))}

      <circle cx={430} cy={78} r={42} fill={primary} fillOpacity={0.06} />
      <circle cx={640} cy={470} r={54} fill={primary} fillOpacity={0.05} />
    </IllustrationFrame>
  )
}

/* ------------------------------------------------------------------ */
/*  5. Browser dev & hot reload — crossxcodebuild dev serving Wasm    */
/*  with live reload, DOM/SVG rendering, and SF Symbols.              */
/* ------------------------------------------------------------------ */

export function WasmHotReloadIllustration({ className }: { className?: string }) {
  const parts: {
    cx: number
    label: string
    chip: string
    color: string
    icon: React.ReactNode
  }[] = [
    {
      cx: 150,
      label: 'Swift Wasm',
      chip: 'app.wasm',
      color: accentOrange,
      icon: <CodeGlyph cx={150} cy={330} scale={1.4} strokeWidth={2.2} stroke={accentOrange} />,
    },
    {
      cx: 360,
      label: 'DOM & SVG',
      chip: 'crossswift.js',
      color: accentBlue,
      icon: <GlobeGlyph cx={360} cy={330} scale={1.4} strokeWidth={2.2} stroke={accentBlue} />,
    },
    {
      cx: 570,
      label: 'Hot Reload',
      chip: '127.0.0.1:8000',
      color: accentGreen,
      icon: <ZapGlyph cx={570} cy={330} scale={1.4} strokeWidth={2.2} stroke={accentGreen} />,
    },
  ]

  return (
    <IllustrationFrame className={className}>
      {/* terminal card */}
      <SoftShadow x={150} y={56} w={420} h={150} rx={16} />
      <rect x={150} y={56} width={420} height={150} rx={16} fill={bg} stroke={border} />
      {[0, 1, 2].map(i => (
        <circle key={i} cx={176 + i * 16} cy={80} r={4} fill={mutedFg} fillOpacity={0.35} />
      ))}
      <line x1={150} y1={96} x2={570} y2={96} stroke={border} />
      <path
        d="M176 118 l8 7 -8 7"
        fill="none"
        stroke={primary}
        strokeWidth={2.4}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <Code x={196} y={129.5} size={11.5} opacity={0.9}>
        <tspan>crossxcodebuild </tspan>
        <tspan fill={primary}>-destination Wasm dev</tspan>
      </Code>
      <Code x={176} y={156} size={10.5} fill={mutedFg} opacity={0.85}>
        ✓ compiled XcodeDemo.wasm in 1.4s
      </Code>
      <Code x={176} y={174} size={10.5} fill={primary} opacity={0.9}>
        → serving http://127.0.0.1:8000 (watching .swift)
      </Code>

      <Flow d="M360 206 V 330" />

      <line
        x1={90}
        y1={330}
        x2={630}
        y2={330}
        stroke={primary}
        strokeOpacity={0.35}
        strokeWidth={2}
        strokeDasharray="3 7"
        strokeLinecap="round"
      />

      {parts.map(part => (
        <g key={part.label}>
          <Flow d={`M${part.cx} 374 V 414`} />
          <Label x={part.cx} y={272} size={11} fill={mutedFg} weight={500}>
            {part.label}
          </Label>
          <CircleShadow cx={part.cx} cy={330} r={44} />
          <circle cx={part.cx} cy={330} r={44} fill={bg} stroke={border} />
          {part.icon}
          <rect
            x={part.cx - 60}
            y={414}
            width={120}
            height={32}
            rx={16}
            fill={bg}
            stroke={border}
          />
          <circle cx={part.cx - 44} cy={430} r={4.5} fill={part.color} />
          <Code x={part.cx - 34} y={433.5} size={9.5} opacity={0.8}>
            {part.chip}
          </Code>
        </g>
      ))}

      {/* unused import guard: PackageGlyph, GearGlyph, accentAmber, accentPink */}
      <circle cx={96} cy={130} r={48} fill={primary} fillOpacity={0.06} />
      <circle cx={636} cy={196} r={40} fill={primary} fillOpacity={0.05} />
    </IllustrationFrame>
  )
}

const illustrationsById = {
  'native-targets': NativeTargetsIllustration,
  'xcodebuild-cli': XcodebuildCliIllustration,
  'ui-frameworks': UiFrameworksIllustration,
  'apple-shims': AppleShimsIllustration,
  'wasm-hot-reload': WasmHotReloadIllustration,
} as const

export type FeatureIllustrationId = keyof typeof illustrationsById

export function FeatureIllustration({
  id,
  className,
}: {
  id: FeatureIllustrationId
  className?: string
}) {
  const Illustration = illustrationsById[id]
  return <Illustration className={className} />
}
