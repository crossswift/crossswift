import { cn } from '@/lib/utils'
import type { BrandIcon } from './illustration-primitives'
import {
  accentAmber,
  accentBlue,
  accentGreen,
  accentOrange,
  accentPink,
  bg,
  border,
  BrandMark,
  CheckBadge,
  CircleShadow,
  Code,
  CodeGlyph,
  fg,
  GlobeGlyph,
  HammerGlyph,
  Label,
  LayersGlyph,
  mutedFg,
  primary,
  round2,
  SoftShadow,
} from './illustration-primitives'

/* ------------------------------------------------------------------ */
/*  Hero — SwiftUI source & .xcodeproj flowing through CrossXcodeBuild */
/*  (Parse → Compile → Host) and fanning out to 5 native targets:      */
/*  Windows, Linux, WebAssembly, Android, and HarmonyOS.               */
/* ------------------------------------------------------------------ */

const NODE_R = 38

const stations = [
  { x: 350, y: 225, label: 'Parse' },
  { x: 468, y: 310, label: 'Compile' },
  { x: 576, y: 225, label: 'Host' },
] as const

const destinations: {
  x: number
  y: number
  color: string
  icon: BrandIcon | 'wasm'
  label: string
}[] = [
  { x: 730, y: 76, color: accentBlue, icon: 'windows', label: 'Windows' },
  { x: 750, y: 162, color: accentAmber, icon: 'linux', label: 'Linux' },
  { x: 754, y: 250, color: accentPink, icon: 'wasm', label: 'WebAssembly' },
  { x: 744, y: 338, color: accentGreen, icon: 'android', label: 'Android' },
  { x: 716, y: 422, color: accentOrange, icon: 'harmonyos', label: 'HarmonyOS' },
]

function StationIcon({ index, cx, cy }: { index: number; cx: number; cy: number }) {
  if (index === 0) {
    return <CodeGlyph cx={cx} cy={cy} scale={1.35} stroke={primary} />
  }
  if (index === 1) {
    return <HammerGlyph cx={cx} cy={cy} scale={1.35} stroke={primary} />
  }
  return <LayersGlyph cx={cx} cy={cy} scale={1.35} stroke={primary} />
}

export function HeroIllustration({ className }: { className?: string }) {
  const sourceCard = { x: 48, y: 182, w: 196, h: 142 }
  const outX = sourceCard.x + sourceCard.w
  const outY = sourceCard.y + sourceCard.h / 2

  const [parseNode, compileNode, hostNode] = stations
  const pathD = [
    `M${outX},${outY} C${outX + 38},${outY} ${parseNode.x - NODE_R - 42},${parseNode.y + 8} ${parseNode.x - NODE_R + 6},${parseNode.y + 2}`,
    `M${parseNode.x + NODE_R - 6},${parseNode.y + 18} C${parseNode.x + NODE_R + 38},${parseNode.y + 46} ${compileNode.x - NODE_R - 28},${compileNode.y - 30} ${compileNode.x - NODE_R + 6},${compileNode.y - 14}`,
    `M${compileNode.x + NODE_R - 6},${compileNode.y - 16} C${compileNode.x + NODE_R + 34},${compileNode.y - 46} ${hostNode.x - NODE_R - 26},${hostNode.y + 40} ${hostNode.x - NODE_R + 8},${hostNode.y + 16}`,
  ].join(' ')

  const codeLines: { indent: number; keyword?: string; rest?: string }[] = [
    { indent: 0, keyword: 'import', rest: 'SwiftUI' },
    { indent: 0, keyword: 'struct', rest: 'AppView: View {' },
    { indent: 1, keyword: 'VStack', rest: '{ Text("Hi") }' },
    { indent: 0, rest: '}' },
  ]

  return (
    <div className={cn('relative h-full w-full select-none', className)}>
      <svg
        viewBox="0 0 800 500"
        className="size-full"
        fill="none"
        xmlns="http://www.w3.org/2000/svg"
        aria-hidden="true"
      >
        {/* pipeline track */}
        <path
          d={pathD}
          stroke={primary}
          strokeOpacity={0.25}
          strokeWidth={2.5}
          strokeLinecap="round"
        />
        <path
          d={pathD}
          stroke={primary}
          strokeWidth={2.5}
          strokeLinecap="round"
          strokeDasharray="3 11"
        >
          <animate
            attributeName="stroke-dashoffset"
            values="28;0"
            dur="1.4s"
            repeatCount="indefinite"
          />
        </path>

        {/* SwiftUI source card */}
        <SoftShadow
          x={sourceCard.x}
          y={sourceCard.y}
          w={sourceCard.w}
          h={sourceCard.h}
          rx={14}
        />
        <rect
          x={sourceCard.x}
          y={sourceCard.y}
          width={sourceCard.w}
          height={sourceCard.h}
          rx={14}
          fill={bg}
          stroke={border}
        />
        {[0, 1, 2].map(i => (
          <circle
            key={i}
            cx={sourceCard.x + 18 + i * 14}
            cy={sourceCard.y + 17}
            r={3.5}
            fill={mutedFg}
            fillOpacity={0.35}
          />
        ))}
        <line
          x1={sourceCard.x}
          y1={sourceCard.y + 32}
          x2={sourceCard.x + sourceCard.w}
          y2={sourceCard.y + 32}
          stroke={border}
        />
        {codeLines.map((line, i) => (
          <Code
            key={i}
            x={sourceCard.x + 16 + line.indent * 14}
            y={sourceCard.y + 56 + i * 22}
            size={10.5}
          >
            {line.keyword ? (
              <tspan fill={accentOrange} fillOpacity={0.95}>
                {line.keyword}
              </tspan>
            ) : null}
            {line.rest ? (
              <tspan fill={fg} fillOpacity={0.75}>
                {line.keyword ? ` ${line.rest}` : line.rest}
              </tspan>
            ) : null}
          </Code>
        ))}
        <Code
          x={sourceCard.x + sourceCard.w / 2}
          y={sourceCard.y + sourceCard.h + 24}
          size={11}
          fill={mutedFg}
          opacity={0.8}
          anchor="middle"
        >
          ContentView.swift
        </Code>

        {/* pipeline stations */}
        {stations.map((station, index) => (
          <g key={station.label}>
            <circle
              cx={station.x}
              cy={station.y}
              r={NODE_R + 8}
              fill="none"
              stroke={primary}
              strokeOpacity={0.15}
              strokeWidth={1.5}
            />
            <CircleShadow cx={station.x} cy={station.y} r={NODE_R} />
            <circle
              cx={station.x}
              cy={station.y}
              r={NODE_R}
              fill={bg}
              stroke={border}
            />
            <StationIcon index={index} cx={station.x} cy={station.y} />
            <Label x={station.x} y={station.y + NODE_R + 26} size={13} opacity={0.9}>
              {station.label}
            </Label>
          </g>
        ))}
        <CheckBadge cx={hostNode.x + 28} cy={hostNode.y - 28} />

        {/* destination targets */}
        {destinations.map(destination => {
          const angle = Math.atan2(
            destination.y - hostNode.y,
            destination.x - hostNode.x
          )
          const startX = round2(hostNode.x + NODE_R * Math.cos(angle))
          const startY = round2(hostNode.y + NODE_R * Math.sin(angle))
          const d = `M${startX},${startY} C${startX + 48},${startY} ${destination.x - 48},${destination.y} ${destination.x - 24},${destination.y}`
          return (
            <g key={destination.label}>
              <path
                d={d}
                stroke={primary}
                strokeOpacity={0.22}
                strokeWidth={1.5}
                strokeDasharray="2 4"
              />
              <path
                d={d}
                stroke={primary}
                strokeOpacity={0.6}
                strokeWidth={1.5}
                strokeDasharray="2 6"
              >
                <animate
                  attributeName="stroke-dashoffset"
                  values="16;0"
                  dur="0.8s"
                  repeatCount="indefinite"
                />
              </path>

              <CircleShadow cx={destination.x} cy={destination.y} r={24} />
              <circle
                cx={destination.x}
                cy={destination.y}
                r={24}
                fill={bg}
                stroke={border}
              />
              {destination.icon === 'wasm' ? (
                <GlobeGlyph
                  cx={destination.x}
                  cy={destination.y}
                  scale={1.0}
                  stroke={mutedFg}
                />
              ) : (
                <BrandMark
                  icon={destination.icon}
                  cx={destination.x}
                  cy={destination.y}
                  scale={1.0}
                />
              )}
              <circle
                cx={destination.x + 17}
                cy={destination.y - 17}
                r={4}
                fill={destination.color}
              />
              <Label
                x={destination.x}
                y={destination.y + 38}
                size={9.5}
                fill={mutedFg}
                weight={500}
              >
                {destination.label}
              </Label>
            </g>
          )
        })}

        {/* floating particles */}
        <g fill={primary}>
          {[
            { x: 70, y: 90, r: 2, d: 0 },
            { x: 175, y: 125, r: 1.5, d: 0.3 },
            { x: 125, y: 425, r: 2, d: 0.6 },
            { x: 385, y: 88, r: 2.5, d: 0.9 },
            { x: 330, y: 430, r: 1.5, d: 1.2 },
            { x: 540, y: 96, r: 2, d: 1.5 },
            { x: 550, y: 440, r: 1.5, d: 1.8 },
          ].map(particle => (
            <circle
              key={`${particle.x}-${particle.y}`}
              cx={particle.x}
              cy={particle.y}
              r={particle.r}
              fillOpacity={0.35}
            >
              <animate
                attributeName="cy"
                values={`${particle.y};${particle.y - 10};${particle.y}`}
                dur={`${2.5 + particle.d}s`}
                repeatCount="indefinite"
                begin={`${particle.d}s`}
              />
              <animate
                attributeName="fill-opacity"
                values="0.2;0.5;0.2"
                dur={`${2.5 + particle.d}s`}
                repeatCount="indefinite"
                begin={`${particle.d}s`}
              />
            </circle>
          ))}
        </g>

        {/* ambient accents */}
        <circle cx={118} cy={118} r={52} fill={primary} fillOpacity={0.06} />
        <circle cx={630} cy={430} r={58} fill={primary} fillOpacity={0.05} />

        {/* .xcodeproj badge */}
        <g>
          <rect
            x={256}
            y={108}
            width={118}
            height={34}
            rx={17}
            fill={bg}
            stroke={border}
          />
          <circle cx={274} cy={125} r={4.5} fill={accentOrange} />
          <Code x={286} y={129} size={10} opacity={0.75}>
            App.xcodeproj
          </Code>
        </g>
      </svg>
    </div>
  )
}
