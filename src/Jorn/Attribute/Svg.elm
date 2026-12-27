module Jorn.Attribute.Svg exposing
    ( cx, cy, r, rx, ry, x, y, x1, y1, x2, y2, dx, dy, d, points, pathLength
    , viewBox, preserveAspectRatio, transform, transformOrigin
    , fill, fillOpacity, fillRule, stroke, strokeWidth, strokeDasharray
    , strokeDashoffset, strokeLinecap, strokeLinejoin, strokeMiterlimit
    , strokeOpacity, opacity, color, paintOrder, vectorEffect
    , display, visibility, overflow, cursor, pointerEvents, shapeRendering
    , imageRendering, textRendering, colorInterpolation
    , colorInterpolationFilters
    , fontFamily, fontSize, fontSizeAdjust, fontStretch, fontStyle
    , fontVariant, fontWeight, fontWidth, textAnchor, textDecoration
    , textOverflow, textLength, lengthAdjust, letterSpacing, wordSpacing
    , whiteSpace, writingMode, direction, unicodeBidi, dominantBaseline
    , alignmentBaseline, baselineShift, glyphOrientationHorizontal
    , glyphOrientationVertical, rotate, startOffset, side, spacing
    , gradientTransform, gradientUnits, spreadMethod, offset, stopColor
    , stopOpacity, fr, fx, fy, patternContentUnits, patternTransform
    , patternUnits
    , markerStart, markerMid, markerEnd, markerHeight, markerWidth
    , markerUnits, orient, refX, refY
    , clip, clipPath, clipRule, clipPathUnits, mask, maskContentUnits
    , maskUnits, maskType
    , filter, filterUnits, primitiveUnits, in_, in2, result, mode, operator
    , k1, k2, k3, k4, tableValues, amplitude, exponent, intercept, slope
    , baseFrequency, numOctaves, seed, stitchTiles, stdDeviation, edgeMode
    , kernelMatrix, kernelUnitLength, order, divisor, bias, targetX, targetY
    , preserveAlpha, scale, xChannelSelector, yChannelSelector, radius
    , floodColor, floodOpacity
    , lightingColor, diffuseConstant, specularConstant, specularExponent
    , surfaceScale, azimuth, elevation, limitingConeAngle, pointsAtX
    , pointsAtY, pointsAtZ, z
    , attributeName, attributeType, begin, dur, end, repeatCount, repeatDur
    , restart, from, to, by, values, keyTimes, keySplines, keyPoints, calcMode
    , additive, accumulate, origin, path, timelinebegin, playbackorder
    , requiredExtensions, requiredFeatures, systemLanguage
    , version
    )

{-| Attributes for SVG elements, the ones `Jorn.Element.Svg` makes. Each takes
its value as a string, written the way SVG writes it, as in elm/svg:

    import Jorn.Attribute.Svg as SvgAttr
    import Jorn.Element.Svg as Svg

    Svg.svg [ SvgAttr.viewBox "0 0 40 40" ]
        [ Svg.circle [ SvgAttr.cx "20", SvgAttr.cy "20", SvgAttr.r "16", SvgAttr.fill "teal" ] [] ]

The attributes every element has, like `class`, `id`, `style`, `width`,
`height` and `href`, are in `Jorn.Attribute`, and `Jorn.Attribute.attribute`
sets any attribute that isn't here. Everything else in SVG 2 is, apart from the
`xlink:` and `xml:` attributes it deprecates.


# Shapes and lines

`cx`, `cy` and `r` place and size a `circle`, `x1` to `y2` draw a `line`,
`points` a `polygon` or `polyline`, and `d` a `path`. A `rect` takes `x` and
`y` from here, and `width` and `height` from `Jorn.Attribute`.

@docs cx, cy, r, rx, ry, x, y, x1, y1, x2, y2, dx, dy, d, points, pathLength


# Coordinates

`viewBox` sets the coordinates an `svg`, `symbol`, `marker` or `pattern` draws
in, as `"minX minY width height"`, and `preserveAspectRatio` how they fit the
space it has.

@docs viewBox, preserveAspectRatio, transform, transformOrigin


# Fill and stroke

@docs fill, fillOpacity, fillRule, stroke, strokeWidth, strokeDasharray
@docs strokeDashoffset, strokeLinecap, strokeLinejoin, strokeMiterlimit
@docs strokeOpacity, opacity, color, paintOrder, vectorEffect


# Rendering

@docs display, visibility, overflow, cursor, pointerEvents, shapeRendering
@docs imageRendering, textRendering, colorInterpolation
@docs colorInterpolationFilters


# Text

For `text`, `tspan` and `textPath`.

@docs fontFamily, fontSize, fontSizeAdjust, fontStretch, fontStyle
@docs fontVariant, fontWeight, fontWidth, textAnchor, textDecoration
@docs textOverflow, textLength, lengthAdjust, letterSpacing, wordSpacing
@docs whiteSpace, writingMode, direction, unicodeBidi, dominantBaseline
@docs alignmentBaseline, baselineShift, glyphOrientationHorizontal
@docs glyphOrientationVertical, rotate, startOffset, side, spacing


# Gradients and patterns

@docs gradientTransform, gradientUnits, spreadMethod, offset, stopColor
@docs stopOpacity, fr, fx, fy, patternContentUnits, patternTransform
@docs patternUnits


# Markers

`markerStart`, `markerMid` and `markerEnd` put a `marker` on a shape, as
`"url(#id)"`. The rest are for the `marker` itself.

@docs markerStart, markerMid, markerEnd, markerHeight, markerWidth
@docs markerUnits, orient, refX, refY


# Clipping and masking

@docs clip, clipPath, clipRule, clipPathUnits, mask, maskContentUnits
@docs maskUnits, maskType


# Filters

`filter` applies a `filter` element to the element it's on, as `"url(#id)"`.
The rest are for the `filter` element and its `fe` primitives.

@docs filter, filterUnits, primitiveUnits, in_, in2, result, mode, operator
@docs k1, k2, k3, k4, tableValues, amplitude, exponent, intercept, slope
@docs baseFrequency, numOctaves, seed, stitchTiles, stdDeviation, edgeMode
@docs kernelMatrix, kernelUnitLength, order, divisor, bias, targetX, targetY
@docs preserveAlpha, scale, xChannelSelector, yChannelSelector, radius
@docs floodColor, floodOpacity


# Lighting

For `feDiffuseLighting`, `feSpecularLighting` and their lights.

@docs lightingColor, diffuseConstant, specularConstant, specularExponent
@docs surfaceScale, azimuth, elevation, limitingConeAngle, pointsAtX
@docs pointsAtY, pointsAtZ, z


# Animation

For `animate`, `animateMotion`, `animateTransform` and `set`.

@docs attributeName, attributeType, begin, dur, end, repeatCount, repeatDur
@docs restart, from, to, by, values, keyTimes, keySplines, keyPoints, calcMode
@docs additive, accumulate, origin, path, timelinebegin, playbackorder


# Conditions

An element with these only shows when the browser meets them, usually as a
child of `switch`.

@docs requiredExtensions, requiredFeatures, systemLanguage


# Other

@docs version

-}

import Jorn.Attribute as Attribute exposing (Attribute)
import Jorn.Internal.Vdom as Vdom


{-| The x coordinate of the center of a `circle`, `ellipse` or
`radialGradient`.
-}
cx : String -> Attribute msg
cx =
    Vdom.Attr "cx"


{-| The y coordinate of the center of a `circle`, `ellipse` or
`radialGradient`.
-}
cy : String -> Attribute msg
cy =
    Vdom.Attr "cy"


{-| The radius of a `circle` or `radialGradient`.
-}
r : String -> Attribute msg
r =
    Vdom.Attr "r"


{-| The horizontal radius of an `ellipse`, or of a `rect`'s rounded corners.
-}
rx : String -> Attribute msg
rx =
    Vdom.Attr "rx"


{-| The vertical radius of an `ellipse`, or of a `rect`'s rounded corners.
-}
ry : String -> Attribute msg
ry =
    Vdom.Attr "ry"


{-| The x coordinate of where an element is, like a `rect` or a `text`.
-}
x : String -> Attribute msg
x =
    Vdom.Attr "x"


{-| The y coordinate of where an element is, like a `rect` or a `text`.
-}
y : String -> Attribute msg
y =
    Vdom.Attr "y"


{-| The x coordinate of where a `line` or `linearGradient` starts.
-}
x1 : String -> Attribute msg
x1 =
    Vdom.Attr "x1"


{-| The y coordinate of where a `line` or `linearGradient` starts.
-}
y1 : String -> Attribute msg
y1 =
    Vdom.Attr "y1"


{-| The x coordinate of where a `line` or `linearGradient` ends.
-}
x2 : String -> Attribute msg
x2 =
    Vdom.Attr "x2"


{-| The y coordinate of where a `line` or `linearGradient` ends.
-}
y2 : String -> Attribute msg
y2 =
    Vdom.Attr "y2"


{-| How far to move text across from where it would be, or how far `feOffset`
or `feDropShadow` moves its input.
-}
dx : String -> Attribute msg
dx =
    Vdom.Attr "dx"


{-| How far to move text down from where it would be, or how far `feOffset` or
`feDropShadow` moves its input.
-}
dy : String -> Attribute msg
dy =
    Vdom.Attr "dy"


{-| The commands that draw a `path`, like `"M 10 10 L 90 90"`.
-}
d : String -> Attribute msg
d =
    Vdom.Attr "d"


{-| The points of a `polygon` or `polyline`, like `"0,0 10,0 5,8"`.
-}
points : String -> Attribute msg
points =
    Vdom.Attr "points"


{-| The length a path is taken to have, which distances along it, like dashes,
are measured against.
-}
pathLength : String -> Attribute msg
pathLength =
    Vdom.Attr "pathLength"


{-| The coordinates an `svg`, `symbol`, `marker`, `pattern` or `view` draws
in, as `"minX minY width height"`.
-}
viewBox : String -> Attribute msg
viewBox =
    Vdom.Attr "viewBox"


{-| How a `viewBox` fits the space it's given when their shapes differ, like
`"xMidYMid meet"` or `"none"`.
-}
preserveAspectRatio : String -> Attribute msg
preserveAspectRatio =
    Vdom.Attr "preserveAspectRatio"


{-| Moves, scales, rotates or skews the element, like `"translate(10 20)
rotate(45)"`.
-}
transform : String -> Attribute msg
transform =
    Vdom.Attr "transform"


{-| The point the element's transform happens around, like `"center"`.
-}
transformOrigin : String -> Attribute msg
transformOrigin =
    Vdom.Attr "transform-origin"


{-| What a shape or text is filled with: a color, `"none"`, or a gradient or
pattern as `"url(#id)"`. On an animation, `"freeze"` keeps the last value when
it ends.
-}
fill : String -> Attribute msg
fill =
    Vdom.Attr "fill"


{-| How opaque the fill is, from `"0"` to `"1"`.
-}
fillOpacity : String -> Attribute msg
fillOpacity =
    Vdom.Attr "fill-opacity"


{-| Which parts of a shape that crosses itself are inside it: `"nonzero"` or
`"evenodd"`.
-}
fillRule : String -> Attribute msg
fillRule =
    Vdom.Attr "fill-rule"


{-| What a shape's outline is drawn with: a color, `"none"`, or a gradient or
pattern as `"url(#id)"`.
-}
stroke : String -> Attribute msg
stroke =
    Vdom.Attr "stroke"


{-| How wide the outline is.
-}
strokeWidth : String -> Attribute msg
strokeWidth =
    Vdom.Attr "stroke-width"


{-| The lengths of the dashes and gaps in a dashed outline, like `"4 2"`.
-}
strokeDasharray : String -> Attribute msg
strokeDasharray =
    Vdom.Attr "stroke-dasharray"


{-| How far into its dashes the outline starts.
-}
strokeDashoffset : String -> Attribute msg
strokeDashoffset =
    Vdom.Attr "stroke-dashoffset"


{-| The shape at the ends of open lines: `"butt"`, `"round"` or `"square"`.
-}
strokeLinecap : String -> Attribute msg
strokeLinecap =
    Vdom.Attr "stroke-linecap"


{-| The shape where lines meet: `"miter"`, `"round"` or `"bevel"`.
-}
strokeLinejoin : String -> Attribute msg
strokeLinejoin =
    Vdom.Attr "stroke-linejoin"


{-| How far a pointed join can stick out, in multiples of `strokeWidth`,
before it's cut off.
-}
strokeMiterlimit : String -> Attribute msg
strokeMiterlimit =
    Vdom.Attr "stroke-miterlimit"


{-| How opaque the outline is, from `"0"` to `"1"`.
-}
strokeOpacity : String -> Attribute msg
strokeOpacity =
    Vdom.Attr "stroke-opacity"


{-| How opaque the element and everything in it are, from `"0"` to `"1"`.
-}
opacity : String -> Attribute msg
opacity =
    Vdom.Attr "opacity"


{-| The color that `"currentColor"` stands for in the element's other colors.
-}
color : String -> Attribute msg
color =
    Vdom.Attr "color"


{-| The order the fill, outline and markers are painted in. `"stroke"` puts
the outline behind the fill.
-}
paintOrder : String -> Attribute msg
paintOrder =
    Vdom.Attr "paint-order"


{-| `"non-scaling-stroke"` keeps the outline the same width however the
element is scaled.
-}
vectorEffect : String -> Attribute msg
vectorEffect =
    Vdom.Attr "vector-effect"


{-| `"none"` leaves the element and its children out of the drawing.
-}
display : String -> Attribute msg
display =
    Vdom.Attr "display"


{-| `"hidden"` hides the element and keeps its place, and a child can show
itself again with `"visible"`.
-}
visibility : String -> Attribute msg
visibility =
    Vdom.Attr "visibility"


{-| Whether what's outside a viewport, like a nested `svg`'s or a `marker`'s,
shows: `"visible"`, or `"hidden"` to clip it.
-}
overflow : String -> Attribute msg
overflow =
    Vdom.Attr "overflow"


{-| The mouse cursor over the element, like `"pointer"`.
-}
cursor : String -> Attribute msg
cursor =
    Vdom.Attr "cursor"


{-| When the element gets pointer events, like `"none"`, `"visiblePainted"` or
`"all"`.
-}
pointerEvents : String -> Attribute msg
pointerEvents =
    Vdom.Attr "pointer-events"


{-| What to favor when drawing shapes: `"auto"`, `"optimizeSpeed"`,
`"crispEdges"` or `"geometricPrecision"`.
-}
shapeRendering : String -> Attribute msg
shapeRendering =
    Vdom.Attr "shape-rendering"


{-| What to favor when scaling images: `"auto"`, `"optimizeSpeed"` or
`"optimizeQuality"`.
-}
imageRendering : String -> Attribute msg
imageRendering =
    Vdom.Attr "image-rendering"


{-| What to favor when drawing text: `"auto"`, `"optimizeSpeed"`,
`"optimizeLegibility"` or `"geometricPrecision"`.
-}
textRendering : String -> Attribute msg
textRendering =
    Vdom.Attr "text-rendering"


{-| The color space that gradients and compositing work in: `"sRGB"` or
`"linearRGB"`.
-}
colorInterpolation : String -> Attribute msg
colorInterpolation =
    Vdom.Attr "color-interpolation"


{-| The color space that filters work in: `"linearRGB"`, the default, or
`"sRGB"`.
-}
colorInterpolationFilters : String -> Attribute msg
colorInterpolationFilters =
    Vdom.Attr "color-interpolation-filters"


{-| The font, like `"Georgia, serif"`.
-}
fontFamily : String -> Attribute msg
fontFamily =
    Vdom.Attr "font-family"


{-| The size of the font.
-}
fontSize : String -> Attribute msg
fontSize =
    Vdom.Attr "font-size"


{-| Scales the font so that its lowercase letters are this fraction of
`fontSize` tall, whichever font is used.
-}
fontSizeAdjust : String -> Attribute msg
fontSizeAdjust =
    Vdom.Attr "font-size-adjust"


{-| How condensed or expanded the font is, like `"condensed"` or `"125%"`. Its
newer name is `fontWidth`.
-}
fontStretch : String -> Attribute msg
fontStretch =
    Vdom.Attr "font-stretch"


{-| `"normal"`, `"italic"` or `"oblique"`.
-}
fontStyle : String -> Attribute msg
fontStyle =
    Vdom.Attr "font-style"


{-| Other forms of the font's glyphs, like `"small-caps"`.
-}
fontVariant : String -> Attribute msg
fontVariant =
    Vdom.Attr "font-variant"


{-| How bold the font is, like `"bold"` or `"300"`.
-}
fontWeight : String -> Attribute msg
fontWeight =
    Vdom.Attr "font-weight"


{-| How condensed or expanded the font is, like `"condensed"` or `"125%"`. The
newer name for `fontStretch`.
-}
fontWidth : String -> Attribute msg
fontWidth =
    Vdom.Attr "font-width"


{-| Which part of the text is at its position: `"start"`, `"middle"` or
`"end"`.
-}
textAnchor : String -> Attribute msg
textAnchor =
    Vdom.Attr "text-anchor"


{-| Lines on the text, like `"underline"` or `"line-through"`.
-}
textDecoration : String -> Attribute msg
textDecoration =
    Vdom.Attr "text-decoration"


{-| How text that doesn't fit is shown, like `"ellipsis"`.
-}
textOverflow : String -> Attribute msg
textOverflow =
    Vdom.Attr "text-overflow"


{-| The length the text should take up, which the browser fits it to as
`lengthAdjust` says.
-}
textLength : String -> Attribute msg
textLength =
    Vdom.Attr "textLength"


{-| How text is fitted to its `textLength`: `"spacing"` or
`"spacingAndGlyphs"`.
-}
lengthAdjust : String -> Attribute msg
lengthAdjust =
    Vdom.Attr "lengthAdjust"


{-| Extra space between letters.
-}
letterSpacing : String -> Attribute msg
letterSpacing =
    Vdom.Attr "letter-spacing"


{-| Extra space between words.
-}
wordSpacing : String -> Attribute msg
wordSpacing =
    Vdom.Attr "word-spacing"


{-| How spaces and line breaks in the text are handled, like `"pre"`.
-}
whiteSpace : String -> Attribute msg
whiteSpace =
    Vdom.Attr "white-space"


{-| Whether text runs across or down, like `"horizontal-tb"` or
`"vertical-rl"`.
-}
writingMode : String -> Attribute msg
writingMode =
    Vdom.Attr "writing-mode"


{-| The direction of the text: `"ltr"` or `"rtl"`.
-}
direction : String -> Attribute msg
direction =
    Vdom.Attr "direction"


{-| How text in both directions is ordered, with `direction`, like `"embed"`
or `"bidi-override"`.
-}
unicodeBidi : String -> Attribute msg
unicodeBidi =
    Vdom.Attr "unicode-bidi"


{-| Which baseline of the text is at its position, like `"middle"` or
`"hanging"`.
-}
dominantBaseline : String -> Attribute msg
dominantBaseline =
    Vdom.Attr "dominant-baseline"


{-| Which baseline of a `tspan` or `textPath` lines up with its parent's, like
`"middle"`.
-}
alignmentBaseline : String -> Attribute msg
alignmentBaseline =
    Vdom.Attr "alignment-baseline"


{-| Moves text up or down from its baseline, like `"super"`, `"sub"` or a
length.
-}
baselineShift : String -> Attribute msg
baselineShift =
    Vdom.Attr "baseline-shift"


{-| How glyphs are turned in text that runs across. Deprecated, and browsers
ignore it.
-}
glyphOrientationHorizontal : String -> Attribute msg
glyphOrientationHorizontal =
    Vdom.Attr "glyph-orientation-horizontal"


{-| How glyphs are turned in text that runs down. Deprecated: CSS's
`text-orientation` replaces it.
-}
glyphOrientationVertical : String -> Attribute msg
glyphOrientationVertical =
    Vdom.Attr "glyph-orientation-vertical"


{-| How much to turn each glyph of a `text` or `tspan`, or, on `animateMotion`, how
to turn the element along its path.
-}
rotate : String -> Attribute msg
rotate =
    Vdom.Attr "rotate"


{-| How far along its path a `textPath` starts.
-}
startOffset : String -> Attribute msg
startOffset =
    Vdom.Attr "startOffset"


{-| Which side of its path a `textPath` is on: `"left"` or `"right"`.
-}
side : String -> Attribute msg
side =
    Vdom.Attr "side"


{-| How a `textPath` places glyphs along its path: `"exact"` or `"auto"`.
-}
spacing : String -> Attribute msg
spacing =
    Vdom.Attr "spacing"


{-| A transform for a gradient, like `"rotate(45)"`.
-}
gradientTransform : String -> Attribute msg
gradientTransform =
    Vdom.Attr "gradientTransform"


{-| What a gradient's coordinates are relative to: `"objectBoundingBox"`, the
default, or `"userSpaceOnUse"`.
-}
gradientUnits : String -> Attribute msg
gradientUnits =
    Vdom.Attr "gradientUnits"


{-| What a gradient does past its ends: `"pad"`, `"reflect"` or `"repeat"`.
-}
spreadMethod : String -> Attribute msg
spreadMethod =
    Vdom.Attr "spreadMethod"


{-| Where a `stop` is along its gradient, from `"0"` to `"1"` or as a
percentage. On an `feFunc` element, the offset of its function.
-}
offset : String -> Attribute msg
offset =
    Vdom.Attr "offset"


{-| The color of a gradient's `stop`.
-}
stopColor : String -> Attribute msg
stopColor =
    Vdom.Attr "stop-color"


{-| How opaque a gradient's `stop` is, from `"0"` to `"1"`.
-}
stopOpacity : String -> Attribute msg
stopOpacity =
    Vdom.Attr "stop-opacity"


{-| The radius of a `radialGradient`'s focal circle.
-}
fr : String -> Attribute msg
fr =
    Vdom.Attr "fr"


{-| The x coordinate of a `radialGradient`'s focal point.
-}
fx : String -> Attribute msg
fx =
    Vdom.Attr "fx"


{-| The y coordinate of a `radialGradient`'s focal point.
-}
fy : String -> Attribute msg
fy =
    Vdom.Attr "fy"


{-| What a `pattern`'s contents are measured in: `"userSpaceOnUse"`, the
default, or `"objectBoundingBox"`.
-}
patternContentUnits : String -> Attribute msg
patternContentUnits =
    Vdom.Attr "patternContentUnits"


{-| A transform for a `pattern`, like `"rotate(45)"`.
-}
patternTransform : String -> Attribute msg
patternTransform =
    Vdom.Attr "patternTransform"


{-| What a `pattern`'s `x`, `y`, `width` and `height` are relative to:
`"objectBoundingBox"`, the default, or `"userSpaceOnUse"`.
-}
patternUnits : String -> Attribute msg
patternUnits =
    Vdom.Attr "patternUnits"


{-| The `marker` at the first vertex of a line, path, polyline or polygon, as
`"url(#id)"`.
-}
markerStart : String -> Attribute msg
markerStart =
    Vdom.Attr "marker-start"


{-| The `marker` at every vertex but the first and the last, as `"url(#id)"`.
-}
markerMid : String -> Attribute msg
markerMid =
    Vdom.Attr "marker-mid"


{-| The `marker` at the last vertex, as `"url(#id)"`.
-}
markerEnd : String -> Attribute msg
markerEnd =
    Vdom.Attr "marker-end"


{-| The height of a `marker`'s viewport.
-}
markerHeight : String -> Attribute msg
markerHeight =
    Vdom.Attr "markerHeight"


{-| The width of a `marker`'s viewport.
-}
markerWidth : String -> Attribute msg
markerWidth =
    Vdom.Attr "markerWidth"


{-| What a `marker`'s size is relative to: `"strokeWidth"`, the default, or
`"userSpaceOnUse"`.
-}
markerUnits : String -> Attribute msg
markerUnits =
    Vdom.Attr "markerUnits"


{-| How a `marker` is turned: an angle, `"auto"` to follow the path, or
`"auto-start-reverse"`, which also turns the first one round.
-}
orient : String -> Attribute msg
orient =
    Vdom.Attr "orient"


{-| The x coordinate of the point in a `marker` or `symbol` that goes where
it's placed.
-}
refX : String -> Attribute msg
refX =
    Vdom.Attr "refX"


{-| The y coordinate of the point in a `marker` or `symbol` that goes where
it's placed.
-}
refY : String -> Attribute msg
refY =
    Vdom.Attr "refY"


{-| The rectangle that an element with its own viewport is clipped to.
Deprecated: use `clipPath`.
-}
clip : String -> Attribute msg
clip =
    Vdom.Attr "clip"


{-| The `clipPath` element that clips this one, as `"url(#id)"`.
-}
clipPath : String -> Attribute msg
clipPath =
    Vdom.Attr "clip-path"


{-| Which parts of a shape in a `clipPath` are inside it: `"nonzero"` or
`"evenodd"`.
-}
clipRule : String -> Attribute msg
clipRule =
    Vdom.Attr "clip-rule"


{-| What a `clipPath`'s contents are measured in: `"userSpaceOnUse"`, the
default, or `"objectBoundingBox"`.
-}
clipPathUnits : String -> Attribute msg
clipPathUnits =
    Vdom.Attr "clipPathUnits"


{-| The `mask` element this one is drawn through, as `"url(#id)"`.
-}
mask : String -> Attribute msg
mask =
    Vdom.Attr "mask"


{-| What a `mask`'s contents are measured in: `"userSpaceOnUse"`, the default,
or `"objectBoundingBox"`.
-}
maskContentUnits : String -> Attribute msg
maskContentUnits =
    Vdom.Attr "maskContentUnits"


{-| What a `mask`'s `x`, `y`, `width` and `height` are relative to:
`"objectBoundingBox"`, the default, or `"userSpaceOnUse"`.
-}
maskUnits : String -> Attribute msg
maskUnits =
    Vdom.Attr "maskUnits"


{-| Which part of a `mask` element hides what's under it: how bright it is,
`"luminance"`, or how opaque, `"alpha"`.
-}
maskType : String -> Attribute msg
maskType =
    Vdom.Attr "mask-type"


{-| The `filter` element this one is drawn through, as `"url(#id)"`.
-}
filter : String -> Attribute msg
filter =
    Vdom.Attr "filter"


{-| What a `filter`'s `x`, `y`, `width` and `height` are relative to:
`"objectBoundingBox"`, the default, or `"userSpaceOnUse"`.
-}
filterUnits : String -> Attribute msg
filterUnits =
    Vdom.Attr "filterUnits"


{-| What the coordinates of a `filter`'s primitives are measured in:
`"userSpaceOnUse"`, the default, or `"objectBoundingBox"`.
-}
primitiveUnits : String -> Attribute msg
primitiveUnits =
    Vdom.Attr "primitiveUnits"


{-| The input of a filter primitive: `"SourceGraphic"`, `"SourceAlpha"`, or another
primitive's `result`. `in` is a keyword in Elm.
-}
in_ : String -> Attribute msg
in_ =
    Vdom.Attr "in"


{-| The second input of a filter primitive that takes two, like `feBlend` or
`feComposite`.
-}
in2 : String -> Attribute msg
in2 =
    Vdom.Attr "in2"


{-| A name for a filter primitive's output, which later primitives can take
with `in_` or `in2`.
-}
result : String -> Attribute msg
result =
    Vdom.Attr "result"


{-| How `feBlend` blends its inputs, like `"multiply"` or `"screen"`.
-}
mode : String -> Attribute msg
mode =
    Vdom.Attr "mode"


{-| How `feComposite` combines its inputs, like `"over"`, `"in"` or
`"arithmetic"`, or whether `feMorphology` thickens, with `"dilate"`, or thins,
with `"erode"`.
-}
operator : String -> Attribute msg
operator =
    Vdom.Attr "operator"


{-| For `feComposite`'s `"arithmetic"` operator, which works out `k1 * in *
in2 + k2 * in + k3 * in2 + k4`.
-}
k1 : String -> Attribute msg
k1 =
    Vdom.Attr "k1"


{-| For `feComposite`'s `"arithmetic"` operator. See `k1`.
-}
k2 : String -> Attribute msg
k2 =
    Vdom.Attr "k2"


{-| For `feComposite`'s `"arithmetic"` operator. See `k1`.
-}
k3 : String -> Attribute msg
k3 =
    Vdom.Attr "k3"


{-| For `feComposite`'s `"arithmetic"` operator. See `k1`.
-}
k4 : String -> Attribute msg
k4 =
    Vdom.Attr "k4"


{-| The values of an `feFunc` element's `"table"` or `"discrete"` function.
-}
tableValues : String -> Attribute msg
tableValues =
    Vdom.Attr "tableValues"


{-| The amplitude of an `feFunc` element's `"gamma"` function.
-}
amplitude : String -> Attribute msg
amplitude =
    Vdom.Attr "amplitude"


{-| The exponent of an `feFunc` element's `"gamma"` function.
-}
exponent : String -> Attribute msg
exponent =
    Vdom.Attr "exponent"


{-| Where an `feFunc` element's `"linear"` function starts.
-}
intercept : String -> Attribute msg
intercept =
    Vdom.Attr "intercept"


{-| The slope of an `feFunc` element's `"linear"` function.
-}
slope : String -> Attribute msg
slope =
    Vdom.Attr "slope"


{-| How fine `feTurbulence`'s noise is: one number, or one for x and one for
y.
-}
baseFrequency : String -> Attribute msg
baseFrequency =
    Vdom.Attr "baseFrequency"


{-| How many layers of noise `feTurbulence` adds together.
-}
numOctaves : String -> Attribute msg
numOctaves =
    Vdom.Attr "numOctaves"


{-| The number `feTurbulence`'s random noise starts from.
-}
seed : String -> Attribute msg
seed =
    Vdom.Attr "seed"


{-| Whether `feTurbulence` makes its noise tile seamlessly: `"stitch"` or
`"noStitch"`.
-}
stitchTiles : String -> Attribute msg
stitchTiles =
    Vdom.Attr "stitchTiles"


{-| How much `feGaussianBlur` or `feDropShadow` blurs: one number, or one for
x and one for y.
-}
stdDeviation : String -> Attribute msg
stdDeviation =
    Vdom.Attr "stdDeviation"


{-| What `feConvolveMatrix` or `feGaussianBlur` takes to be past the edges of
its input: `"duplicate"`, `"wrap"` or `"none"`.
-}
edgeMode : String -> Attribute msg
edgeMode =
    Vdom.Attr "edgeMode"


{-| The numbers in `feConvolveMatrix`'s matrix, row by row.
-}
kernelMatrix : String -> Attribute msg
kernelMatrix =
    Vdom.Attr "kernelMatrix"


{-| How big a pixel is for `feConvolveMatrix` and the lighting primitives, in
the filter's units.
-}
kernelUnitLength : String -> Attribute msg
kernelUnitLength =
    Vdom.Attr "kernelUnitLength"


{-| The size of `feConvolveMatrix`'s matrix, like `"3"` for 3 by 3.
-}
order : String -> Attribute msg
order =
    Vdom.Attr "order"


{-| What `feConvolveMatrix` divides each result by.
-}
divisor : String -> Attribute msg
divisor =
    Vdom.Attr "divisor"


{-| What `feConvolveMatrix` adds to each result.
-}
bias : String -> Attribute msg
bias =
    Vdom.Attr "bias"


{-| The column of `feConvolveMatrix`'s matrix that's over the pixel being
worked out.
-}
targetX : String -> Attribute msg
targetX =
    Vdom.Attr "targetX"


{-| The row of `feConvolveMatrix`'s matrix that's over the pixel being worked
out.
-}
targetY : String -> Attribute msg
targetY =
    Vdom.Attr "targetY"


{-| Whether `feConvolveMatrix` leaves the alpha channel as it is: `"true"` or
`"false"`.
-}
preserveAlpha : String -> Attribute msg
preserveAlpha =
    Vdom.Attr "preserveAlpha"


{-| How far `feDisplacementMap` moves pixels.
-}
scale : String -> Attribute msg
scale =
    Vdom.Attr "scale"


{-| Which channel of `in2` moves pixels across in `feDisplacementMap`: `"R"`,
`"G"`, `"B"` or `"A"`.
-}
xChannelSelector : String -> Attribute msg
xChannelSelector =
    Vdom.Attr "xChannelSelector"


{-| Which channel of `in2` moves pixels down in `feDisplacementMap`: `"R"`,
`"G"`, `"B"` or `"A"`.
-}
yChannelSelector : String -> Attribute msg
yChannelSelector =
    Vdom.Attr "yChannelSelector"


{-| How far `feMorphology` thickens or thins: one number, or one for x and one
for y.
-}
radius : String -> Attribute msg
radius =
    Vdom.Attr "radius"


{-| The color `feFlood` fills with, and of `feDropShadow`'s shadow.
-}
floodColor : String -> Attribute msg
floodColor =
    Vdom.Attr "flood-color"


{-| How opaque `feFlood`'s fill and `feDropShadow`'s shadow are, from `"0"` to
`"1"`.
-}
floodOpacity : String -> Attribute msg
floodOpacity =
    Vdom.Attr "flood-opacity"


{-| The color of the light for `feDiffuseLighting` and `feSpecularLighting`.
-}
lightingColor : String -> Attribute msg
lightingColor =
    Vdom.Attr "lighting-color"


{-| How much light `feDiffuseLighting`'s surface reflects.
-}
diffuseConstant : String -> Attribute msg
diffuseConstant =
    Vdom.Attr "diffuseConstant"


{-| How much light `feSpecularLighting`'s surface reflects.
-}
specularConstant : String -> Attribute msg
specularConstant =
    Vdom.Attr "specularConstant"


{-| How shiny `feSpecularLighting`'s surface is: the bigger, the sharper the
highlights.
-}
specularExponent : String -> Attribute msg
specularExponent =
    Vdom.Attr "specularExponent"


{-| How high the lighting primitives take the surface to be where the input is
opaque.
-}
surfaceScale : String -> Attribute msg
surfaceScale =
    Vdom.Attr "surfaceScale"


{-| The direction an `feDistantLight` comes from, in degrees, around from the
x axis.
-}
azimuth : String -> Attribute msg
azimuth =
    Vdom.Attr "azimuth"


{-| How high an `feDistantLight` is above the drawing, in degrees.
-}
elevation : String -> Attribute msg
elevation =
    Vdom.Attr "elevation"


{-| How wide an `feSpotLight`'s beam is, in degrees. No light falls outside
it.
-}
limitingConeAngle : String -> Attribute msg
limitingConeAngle =
    Vdom.Attr "limitingConeAngle"


{-| The x coordinate of the point an `feSpotLight` points at.
-}
pointsAtX : String -> Attribute msg
pointsAtX =
    Vdom.Attr "pointsAtX"


{-| The y coordinate of the point an `feSpotLight` points at.
-}
pointsAtY : String -> Attribute msg
pointsAtY =
    Vdom.Attr "pointsAtY"


{-| The z coordinate of the point an `feSpotLight` points at.
-}
pointsAtZ : String -> Attribute msg
pointsAtZ =
    Vdom.Attr "pointsAtZ"


{-| The z coordinate of an `fePointLight` or `feSpotLight`.
-}
z : String -> Attribute msg
z =
    Vdom.Attr "z"


{-| The attribute an animation changes. One that names an `on...` attribute
becomes `""`.
-}
attributeName : String -> Attribute msg
attributeName =
    Vdom.Attr "attributeName"


{-| Whether `attributeName` is an attribute or a CSS property: `"XML"`,
`"CSS"` or `"auto"`. Deprecated.
-}
attributeType : String -> Attribute msg
attributeType =
    Vdom.Attr "attributeType"


{-| When an animation starts, like `"2s"` or `"click"`.
-}
begin : String -> Attribute msg
begin =
    Vdom.Attr "begin"


{-| How long one run of an animation takes, like `"3s"`.
-}
dur : String -> Attribute msg
dur =
    Vdom.Attr "dur"


{-| When an animation ends, like `"10s"` or `"click"`.
-}
end : String -> Attribute msg
end =
    Vdom.Attr "end"


{-| How many times an animation runs, or `"indefinite"`.
-}
repeatCount : String -> Attribute msg
repeatCount =
    Vdom.Attr "repeatCount"


{-| How long an animation keeps repeating, or `"indefinite"`.
-}
repeatDur : String -> Attribute msg
repeatDur =
    Vdom.Attr "repeatDur"


{-| Whether an animation can start again: `"always"`, `"whenNotActive"` or
`"never"`.
-}
restart : String -> Attribute msg
restart =
    Vdom.Attr "restart"


{-| The value an animation starts at. A value that would run script becomes
`""`.
-}
from : String -> Attribute msg
from =
    Vdom.Attr "from"


{-| The value an animation ends at. A value that would run script becomes
`""`.
-}
to : String -> Attribute msg
to =
    Vdom.Attr "to"


{-| How much an animation changes its attribute by. A value that would run
script becomes `""`.
-}
by : String -> Attribute msg
by =
    Vdom.Attr "by"


{-| The values an animation goes through, separated by `;`, or, on `feColorMatrix`,
its matrix.
-}
values : String -> Attribute msg
values =
    Vdom.Attr "values"


{-| When an animation reaches each of its `values`, as fractions of `dur` from
`"0"` to `"1"`, separated by semicolons.
-}
keyTimes : String -> Attribute msg
keyTimes =
    Vdom.Attr "keyTimes"


{-| The curves that ease an animation between its `values`, with `calcMode
"spline"`.
-}
keySplines : String -> Attribute msg
keySplines =
    Vdom.Attr "keySplines"


{-| How far along its path an `animateMotion` is at each of its `keyTimes`,
from `"0"` to `"1"`.
-}
keyPoints : String -> Attribute msg
keyPoints =
    Vdom.Attr "keyPoints"


{-| How an animation goes from one value to the next: `"linear"`,
`"discrete"`, `"paced"` or `"spline"`.
-}
calcMode : String -> Attribute msg
calcMode =
    Vdom.Attr "calcMode"


{-| Whether an animation adds to its attribute's value or replaces it: `"sum"`
or `"replace"`.
-}
additive : String -> Attribute msg
additive =
    Vdom.Attr "additive"


{-| Whether each run of a repeating animation carries on from where the last
one ended: `"sum"` or `"none"`.
-}
accumulate : String -> Attribute msg
accumulate =
    Vdom.Attr "accumulate"


{-| Where an `animateMotion`'s motion starts from. Only `"default"` is
defined.
-}
origin : String -> Attribute msg
origin =
    Vdom.Attr "origin"


{-| The path an `animateMotion` follows, or, on `textPath`, the path its text
follows, written like `d`.
-}
path : String -> Attribute msg
path =
    Vdom.Attr "path"


{-| When an `svg`'s animations start counting time: `"loadend"` or
`"loadbegin"`. It's in SVG 2, but browsers don't use it yet.
-}
timelinebegin : String -> Attribute msg
timelinebegin =
    Vdom.Attr "timelinebegin"


{-| `"forwardonly"` for an `svg` whose animations shouldn't be wound back, or
`"all"`. It's in SVG 2, but browsers don't use it yet.
-}
playbackorder : String -> Attribute msg
playbackorder =
    Vdom.Attr "playbackorder"


{-| The extensions the browser must support for the element to show, as URLs
separated by spaces.
-}
requiredExtensions : String -> Attribute msg
requiredExtensions =
    Vdom.Attr "requiredExtensions"


{-| The features the browser must support for the element to show. Removed
from SVG 2, and browsers no longer check it.
-}
requiredFeatures : String -> Attribute msg
requiredFeatures =
    Vdom.Attr "requiredFeatures"


{-| The languages the user must prefer one of for the element to show, like
`"en, fr"`.
-}
systemLanguage : String -> Attribute msg
systemLanguage =
    Vdom.Attr "systemLanguage"


{-| The version of SVG the drawing uses. Browsers ignore it.
-}
version : String -> Attribute msg
version =
    Vdom.Attr "version"
