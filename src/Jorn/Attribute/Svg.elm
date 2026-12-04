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
    , maskUnits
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
    , additive, accumulate, origin, path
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
sets any attribute that isn't here.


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
@docs maskUnits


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
@docs additive, accumulate, origin, path


# Conditions

An element with these only shows when the browser meets them, usually as a
child of `switch`.

@docs requiredExtensions, requiredFeatures, systemLanguage


# Other

@docs version

-}

import Jorn.Attribute as Attribute exposing (Attribute)


{-| The x coordinate of the center of a `circle`, `ellipse` or
`radialGradient`.
-}
cx : String -> Attribute msg
cx =
    Attribute.attribute "cx"


{-| The y coordinate of the center of a `circle`, `ellipse` or
`radialGradient`.
-}
cy : String -> Attribute msg
cy =
    Attribute.attribute "cy"


{-| The radius of a `circle` or `radialGradient`.
-}
r : String -> Attribute msg
r =
    Attribute.attribute "r"


{-| The horizontal radius of an `ellipse`, or of a `rect`'s rounded corners.
-}
rx : String -> Attribute msg
rx =
    Attribute.attribute "rx"


{-| The vertical radius of an `ellipse`, or of a `rect`'s rounded corners.
-}
ry : String -> Attribute msg
ry =
    Attribute.attribute "ry"


{-| The x coordinate of where an element is, like a `rect` or a `text`.
-}
x : String -> Attribute msg
x =
    Attribute.attribute "x"


{-| The y coordinate of where an element is, like a `rect` or a `text`.
-}
y : String -> Attribute msg
y =
    Attribute.attribute "y"


{-| The x coordinate of where a `line` or `linearGradient` starts.
-}
x1 : String -> Attribute msg
x1 =
    Attribute.attribute "x1"


{-| The y coordinate of where a `line` or `linearGradient` starts.
-}
y1 : String -> Attribute msg
y1 =
    Attribute.attribute "y1"


{-| The x coordinate of where a `line` or `linearGradient` ends.
-}
x2 : String -> Attribute msg
x2 =
    Attribute.attribute "x2"


{-| The y coordinate of where a `line` or `linearGradient` ends.
-}
y2 : String -> Attribute msg
y2 =
    Attribute.attribute "y2"


{-| How far to move text across from where it would be, or how far `feOffset`
or `feDropShadow` moves its input.
-}
dx : String -> Attribute msg
dx =
    Attribute.attribute "dx"


{-| How far to move text down from where it would be, or how far `feOffset` or
`feDropShadow` moves its input.
-}
dy : String -> Attribute msg
dy =
    Attribute.attribute "dy"


{-| The commands that draw a `path`, like `"M 10 10 L 90 90"`.
-}
d : String -> Attribute msg
d =
    Attribute.attribute "d"


{-| The points of a `polygon` or `polyline`, like `"0,0 10,0 5,8"`.
-}
points : String -> Attribute msg
points =
    Attribute.attribute "points"


{-| The length a path is taken to have, which distances along it, like dashes,
are measured against.
-}
pathLength : String -> Attribute msg
pathLength =
    Attribute.attribute "pathLength"


{-| The coordinates an `svg`, `symbol`, `marker`, `pattern` or `view` draws
in, as `"minX minY width height"`.
-}
viewBox : String -> Attribute msg
viewBox =
    Attribute.attribute "viewBox"


{-| How a `viewBox` fits the space it's given when their shapes differ, like
`"xMidYMid meet"` or `"none"`.
-}
preserveAspectRatio : String -> Attribute msg
preserveAspectRatio =
    Attribute.attribute "preserveAspectRatio"


{-| Moves, scales, rotates or skews the element, like `"translate(10 20)
rotate(45)"`.
-}
transform : String -> Attribute msg
transform =
    Attribute.attribute "transform"


{-| The point the element's transform happens around, like `"center"`.
-}
transformOrigin : String -> Attribute msg
transformOrigin =
    Attribute.attribute "transform-origin"


{-| What a shape or text is filled with: a color, `"none"`, or a gradient or
pattern as `"url(#id)"`. On an animation, `"freeze"` keeps the last value when
it ends.
-}
fill : String -> Attribute msg
fill =
    Attribute.attribute "fill"


{-| How opaque the fill is, from `"0"` to `"1"`.
-}
fillOpacity : String -> Attribute msg
fillOpacity =
    Attribute.attribute "fill-opacity"


{-| Which parts of a shape that crosses itself are inside it: `"nonzero"` or
`"evenodd"`.
-}
fillRule : String -> Attribute msg
fillRule =
    Attribute.attribute "fill-rule"


{-| What a shape's outline is drawn with: a color, `"none"`, or a gradient or
pattern as `"url(#id)"`.
-}
stroke : String -> Attribute msg
stroke =
    Attribute.attribute "stroke"


{-| How wide the outline is.
-}
strokeWidth : String -> Attribute msg
strokeWidth =
    Attribute.attribute "stroke-width"


{-| The lengths of the dashes and gaps in a dashed outline, like `"4 2"`.
-}
strokeDasharray : String -> Attribute msg
strokeDasharray =
    Attribute.attribute "stroke-dasharray"


{-| How far into its dashes the outline starts.
-}
strokeDashoffset : String -> Attribute msg
strokeDashoffset =
    Attribute.attribute "stroke-dashoffset"


{-| The shape at the ends of open lines: `"butt"`, `"round"` or `"square"`.
-}
strokeLinecap : String -> Attribute msg
strokeLinecap =
    Attribute.attribute "stroke-linecap"


{-| The shape where lines meet: `"miter"`, `"round"` or `"bevel"`.
-}
strokeLinejoin : String -> Attribute msg
strokeLinejoin =
    Attribute.attribute "stroke-linejoin"


{-| How far a pointed join can stick out, in multiples of `strokeWidth`,
before it's cut off.
-}
strokeMiterlimit : String -> Attribute msg
strokeMiterlimit =
    Attribute.attribute "stroke-miterlimit"


{-| How opaque the outline is, from `"0"` to `"1"`.
-}
strokeOpacity : String -> Attribute msg
strokeOpacity =
    Attribute.attribute "stroke-opacity"


{-| How opaque the element and everything in it are, from `"0"` to `"1"`.
-}
opacity : String -> Attribute msg
opacity =
    Attribute.attribute "opacity"


{-| The color that `"currentColor"` stands for in the element's other colors.
-}
color : String -> Attribute msg
color =
    Attribute.attribute "color"


{-| The order the fill, outline and markers are painted in. `"stroke"` puts
the outline behind the fill.
-}
paintOrder : String -> Attribute msg
paintOrder =
    Attribute.attribute "paint-order"


{-| `"non-scaling-stroke"` keeps the outline the same width however the
element is scaled.
-}
vectorEffect : String -> Attribute msg
vectorEffect =
    Attribute.attribute "vector-effect"


{-| `"none"` leaves the element and its children out of the drawing.
-}
display : String -> Attribute msg
display =
    Attribute.attribute "display"


{-| `"hidden"` hides the element and keeps its place, and a child can show
itself again with `"visible"`.
-}
visibility : String -> Attribute msg
visibility =
    Attribute.attribute "visibility"


{-| Whether what's outside a viewport, like a nested `svg`'s or a `marker`'s,
shows: `"visible"`, or `"hidden"` to clip it.
-}
overflow : String -> Attribute msg
overflow =
    Attribute.attribute "overflow"


{-| The mouse cursor over the element, like `"pointer"`.
-}
cursor : String -> Attribute msg
cursor =
    Attribute.attribute "cursor"


{-| When the element gets pointer events, like `"none"`, `"visiblePainted"` or
`"all"`.
-}
pointerEvents : String -> Attribute msg
pointerEvents =
    Attribute.attribute "pointer-events"


{-| What to favor when drawing shapes: `"auto"`, `"optimizeSpeed"`,
`"crispEdges"` or `"geometricPrecision"`.
-}
shapeRendering : String -> Attribute msg
shapeRendering =
    Attribute.attribute "shape-rendering"


{-| What to favor when scaling images: `"auto"`, `"optimizeSpeed"` or
`"optimizeQuality"`.
-}
imageRendering : String -> Attribute msg
imageRendering =
    Attribute.attribute "image-rendering"


{-| What to favor when drawing text: `"auto"`, `"optimizeSpeed"`,
`"optimizeLegibility"` or `"geometricPrecision"`.
-}
textRendering : String -> Attribute msg
textRendering =
    Attribute.attribute "text-rendering"


{-| The color space that gradients and compositing work in: `"sRGB"` or
`"linearRGB"`.
-}
colorInterpolation : String -> Attribute msg
colorInterpolation =
    Attribute.attribute "color-interpolation"


{-| The color space that filters work in: `"linearRGB"`, the default, or
`"sRGB"`.
-}
colorInterpolationFilters : String -> Attribute msg
colorInterpolationFilters =
    Attribute.attribute "color-interpolation-filters"


{-| The font, like `"Georgia, serif"`.
-}
fontFamily : String -> Attribute msg
fontFamily =
    Attribute.attribute "font-family"


{-| The size of the font.
-}
fontSize : String -> Attribute msg
fontSize =
    Attribute.attribute "font-size"


{-| Scales the font so that its lowercase letters are this fraction of
`fontSize` tall, whichever font is used.
-}
fontSizeAdjust : String -> Attribute msg
fontSizeAdjust =
    Attribute.attribute "font-size-adjust"


{-| How condensed or expanded the font is, like `"condensed"` or `"125%"`. Its
newer name is `fontWidth`.
-}
fontStretch : String -> Attribute msg
fontStretch =
    Attribute.attribute "font-stretch"


{-| `"normal"`, `"italic"` or `"oblique"`.
-}
fontStyle : String -> Attribute msg
fontStyle =
    Attribute.attribute "font-style"


{-| Other forms of the font's glyphs, like `"small-caps"`.
-}
fontVariant : String -> Attribute msg
fontVariant =
    Attribute.attribute "font-variant"


{-| How bold the font is, like `"bold"` or `"300"`.
-}
fontWeight : String -> Attribute msg
fontWeight =
    Attribute.attribute "font-weight"


{-| How condensed or expanded the font is, like `"condensed"` or `"125%"`. The
newer name for `fontStretch`.
-}
fontWidth : String -> Attribute msg
fontWidth =
    Attribute.attribute "font-width"


{-| Which part of the text is at its position: `"start"`, `"middle"` or
`"end"`.
-}
textAnchor : String -> Attribute msg
textAnchor =
    Attribute.attribute "text-anchor"


{-| Lines on the text, like `"underline"` or `"line-through"`.
-}
textDecoration : String -> Attribute msg
textDecoration =
    Attribute.attribute "text-decoration"


{-| How text that doesn't fit is shown, like `"ellipsis"`.
-}
textOverflow : String -> Attribute msg
textOverflow =
    Attribute.attribute "text-overflow"


{-| The length the text should take up, which the browser fits it to as
`lengthAdjust` says.
-}
textLength : String -> Attribute msg
textLength =
    Attribute.attribute "textLength"


{-| How text is fitted to its `textLength`: `"spacing"` or
`"spacingAndGlyphs"`.
-}
lengthAdjust : String -> Attribute msg
lengthAdjust =
    Attribute.attribute "lengthAdjust"


{-| Extra space between letters.
-}
letterSpacing : String -> Attribute msg
letterSpacing =
    Attribute.attribute "letter-spacing"


{-| Extra space between words.
-}
wordSpacing : String -> Attribute msg
wordSpacing =
    Attribute.attribute "word-spacing"


{-| How spaces and line breaks in the text are handled, like `"pre"`.
-}
whiteSpace : String -> Attribute msg
whiteSpace =
    Attribute.attribute "white-space"


{-| Whether text runs across or down, like `"horizontal-tb"` or
`"vertical-rl"`.
-}
writingMode : String -> Attribute msg
writingMode =
    Attribute.attribute "writing-mode"


{-| The direction of the text: `"ltr"` or `"rtl"`.
-}
direction : String -> Attribute msg
direction =
    Attribute.attribute "direction"


{-| How text in both directions is ordered, with `direction`, like `"embed"`
or `"bidi-override"`.
-}
unicodeBidi : String -> Attribute msg
unicodeBidi =
    Attribute.attribute "unicode-bidi"


{-| Which baseline of the text is at its position, like `"middle"` or
`"hanging"`.
-}
dominantBaseline : String -> Attribute msg
dominantBaseline =
    Attribute.attribute "dominant-baseline"


{-| Which baseline of a `tspan` or `textPath` lines up with its parent's, like
`"middle"`.
-}
alignmentBaseline : String -> Attribute msg
alignmentBaseline =
    Attribute.attribute "alignment-baseline"


{-| Moves text up or down from its baseline, like `"super"`, `"sub"` or a
length.
-}
baselineShift : String -> Attribute msg
baselineShift =
    Attribute.attribute "baseline-shift"


{-| How glyphs are turned in text that runs across. Deprecated, and browsers
ignore it.
-}
glyphOrientationHorizontal : String -> Attribute msg
glyphOrientationHorizontal =
    Attribute.attribute "glyph-orientation-horizontal"


{-| How glyphs are turned in text that runs down. Deprecated: CSS's
`text-orientation` replaces it.
-}
glyphOrientationVertical : String -> Attribute msg
glyphOrientationVertical =
    Attribute.attribute "glyph-orientation-vertical"


{-| How much to turn each glyph of a `text` or `tspan`, or, on `animateMotion`, how
to turn the element along its path.
-}
rotate : String -> Attribute msg
rotate =
    Attribute.attribute "rotate"


{-| How far along its path a `textPath` starts.
-}
startOffset : String -> Attribute msg
startOffset =
    Attribute.attribute "startOffset"


{-| Which side of its path a `textPath` is on: `"left"` or `"right"`.
-}
side : String -> Attribute msg
side =
    Attribute.attribute "side"


{-| How a `textPath` places glyphs along its path: `"exact"` or `"auto"`.
-}
spacing : String -> Attribute msg
spacing =
    Attribute.attribute "spacing"


{-| A transform for a gradient, like `"rotate(45)"`.
-}
gradientTransform : String -> Attribute msg
gradientTransform =
    Attribute.attribute "gradientTransform"


{-| What a gradient's coordinates are relative to: `"objectBoundingBox"`, the
default, or `"userSpaceOnUse"`.
-}
gradientUnits : String -> Attribute msg
gradientUnits =
    Attribute.attribute "gradientUnits"


{-| What a gradient does past its ends: `"pad"`, `"reflect"` or `"repeat"`.
-}
spreadMethod : String -> Attribute msg
spreadMethod =
    Attribute.attribute "spreadMethod"


{-| Where a `stop` is along its gradient, from `"0"` to `"1"` or as a
percentage. On an `feFunc` element, the offset of its function.
-}
offset : String -> Attribute msg
offset =
    Attribute.attribute "offset"


{-| The color of a gradient's `stop`.
-}
stopColor : String -> Attribute msg
stopColor =
    Attribute.attribute "stop-color"


{-| How opaque a gradient's `stop` is, from `"0"` to `"1"`.
-}
stopOpacity : String -> Attribute msg
stopOpacity =
    Attribute.attribute "stop-opacity"


{-| The radius of a `radialGradient`'s focal circle.
-}
fr : String -> Attribute msg
fr =
    Attribute.attribute "fr"


{-| The x coordinate of a `radialGradient`'s focal point.
-}
fx : String -> Attribute msg
fx =
    Attribute.attribute "fx"


{-| The y coordinate of a `radialGradient`'s focal point.
-}
fy : String -> Attribute msg
fy =
    Attribute.attribute "fy"


{-| What a `pattern`'s contents are measured in: `"userSpaceOnUse"`, the
default, or `"objectBoundingBox"`.
-}
patternContentUnits : String -> Attribute msg
patternContentUnits =
    Attribute.attribute "patternContentUnits"


{-| A transform for a `pattern`, like `"rotate(45)"`.
-}
patternTransform : String -> Attribute msg
patternTransform =
    Attribute.attribute "patternTransform"


{-| What a `pattern`'s `x`, `y`, `width` and `height` are relative to:
`"objectBoundingBox"`, the default, or `"userSpaceOnUse"`.
-}
patternUnits : String -> Attribute msg
patternUnits =
    Attribute.attribute "patternUnits"


{-| The `marker` at the first vertex of a line, path, polyline or polygon, as
`"url(#id)"`.
-}
markerStart : String -> Attribute msg
markerStart =
    Attribute.attribute "marker-start"


{-| The `marker` at every vertex but the first and the last, as `"url(#id)"`.
-}
markerMid : String -> Attribute msg
markerMid =
    Attribute.attribute "marker-mid"


{-| The `marker` at the last vertex, as `"url(#id)"`.
-}
markerEnd : String -> Attribute msg
markerEnd =
    Attribute.attribute "marker-end"


{-| The height of a `marker`'s viewport.
-}
markerHeight : String -> Attribute msg
markerHeight =
    Attribute.attribute "markerHeight"


{-| The width of a `marker`'s viewport.
-}
markerWidth : String -> Attribute msg
markerWidth =
    Attribute.attribute "markerWidth"


{-| What a `marker`'s size is relative to: `"strokeWidth"`, the default, or
`"userSpaceOnUse"`.
-}
markerUnits : String -> Attribute msg
markerUnits =
    Attribute.attribute "markerUnits"


{-| How a `marker` is turned: an angle, `"auto"` to follow the path, or
`"auto-start-reverse"`, which also turns the first one round.
-}
orient : String -> Attribute msg
orient =
    Attribute.attribute "orient"


{-| The x coordinate of the point in a `marker` or `symbol` that goes where
it's placed.
-}
refX : String -> Attribute msg
refX =
    Attribute.attribute "refX"


{-| The y coordinate of the point in a `marker` or `symbol` that goes where
it's placed.
-}
refY : String -> Attribute msg
refY =
    Attribute.attribute "refY"


{-| The rectangle that an element with its own viewport is clipped to.
Deprecated: use `clipPath`.
-}
clip : String -> Attribute msg
clip =
    Attribute.attribute "clip"


{-| The `clipPath` element that clips this one, as `"url(#id)"`.
-}
clipPath : String -> Attribute msg
clipPath =
    Attribute.attribute "clip-path"


{-| Which parts of a shape in a `clipPath` are inside it: `"nonzero"` or
`"evenodd"`.
-}
clipRule : String -> Attribute msg
clipRule =
    Attribute.attribute "clip-rule"


{-| What a `clipPath`'s contents are measured in: `"userSpaceOnUse"`, the
default, or `"objectBoundingBox"`.
-}
clipPathUnits : String -> Attribute msg
clipPathUnits =
    Attribute.attribute "clipPathUnits"


{-| The `mask` element this one is drawn through, as `"url(#id)"`.
-}
mask : String -> Attribute msg
mask =
    Attribute.attribute "mask"


{-| What a `mask`'s contents are measured in: `"userSpaceOnUse"`, the default,
or `"objectBoundingBox"`.
-}
maskContentUnits : String -> Attribute msg
maskContentUnits =
    Attribute.attribute "maskContentUnits"


{-| What a `mask`'s `x`, `y`, `width` and `height` are relative to:
`"objectBoundingBox"`, the default, or `"userSpaceOnUse"`.
-}
maskUnits : String -> Attribute msg
maskUnits =
    Attribute.attribute "maskUnits"


{-| The `filter` element this one is drawn through, as `"url(#id)"`.
-}
filter : String -> Attribute msg
filter =
    Attribute.attribute "filter"


{-| What a `filter`'s `x`, `y`, `width` and `height` are relative to:
`"objectBoundingBox"`, the default, or `"userSpaceOnUse"`.
-}
filterUnits : String -> Attribute msg
filterUnits =
    Attribute.attribute "filterUnits"


{-| What the coordinates of a `filter`'s primitives are measured in:
`"userSpaceOnUse"`, the default, or `"objectBoundingBox"`.
-}
primitiveUnits : String -> Attribute msg
primitiveUnits =
    Attribute.attribute "primitiveUnits"


{-| The input of a filter primitive: `"SourceGraphic"`, `"SourceAlpha"`, or another
primitive's `result`. `in` is a keyword in Elm.
-}
in_ : String -> Attribute msg
in_ =
    Attribute.attribute "in"


{-| The second input of a filter primitive that takes two, like `feBlend` or
`feComposite`.
-}
in2 : String -> Attribute msg
in2 =
    Attribute.attribute "in2"


{-| A name for a filter primitive's output, which later primitives can take
with `in_` or `in2`.
-}
result : String -> Attribute msg
result =
    Attribute.attribute "result"


{-| How `feBlend` blends its inputs, like `"multiply"` or `"screen"`.
-}
mode : String -> Attribute msg
mode =
    Attribute.attribute "mode"


{-| How `feComposite` combines its inputs, like `"over"`, `"in"` or
`"arithmetic"`, or whether `feMorphology` thickens, with `"dilate"`, or thins,
with `"erode"`.
-}
operator : String -> Attribute msg
operator =
    Attribute.attribute "operator"


{-| For `feComposite`'s `"arithmetic"` operator, which works out `k1 * in *
in2 + k2 * in + k3 * in2 + k4`.
-}
k1 : String -> Attribute msg
k1 =
    Attribute.attribute "k1"


{-| For `feComposite`'s `"arithmetic"` operator. See `k1`.
-}
k2 : String -> Attribute msg
k2 =
    Attribute.attribute "k2"


{-| For `feComposite`'s `"arithmetic"` operator. See `k1`.
-}
k3 : String -> Attribute msg
k3 =
    Attribute.attribute "k3"


{-| For `feComposite`'s `"arithmetic"` operator. See `k1`.
-}
k4 : String -> Attribute msg
k4 =
    Attribute.attribute "k4"


{-| The values of an `feFunc` element's `"table"` or `"discrete"` function.
-}
tableValues : String -> Attribute msg
tableValues =
    Attribute.attribute "tableValues"


{-| The amplitude of an `feFunc` element's `"gamma"` function.
-}
amplitude : String -> Attribute msg
amplitude =
    Attribute.attribute "amplitude"


{-| The exponent of an `feFunc` element's `"gamma"` function.
-}
exponent : String -> Attribute msg
exponent =
    Attribute.attribute "exponent"


{-| Where an `feFunc` element's `"linear"` function starts.
-}
intercept : String -> Attribute msg
intercept =
    Attribute.attribute "intercept"


{-| The slope of an `feFunc` element's `"linear"` function.
-}
slope : String -> Attribute msg
slope =
    Attribute.attribute "slope"


{-| How fine `feTurbulence`'s noise is: one number, or one for x and one for
y.
-}
baseFrequency : String -> Attribute msg
baseFrequency =
    Attribute.attribute "baseFrequency"


{-| How many layers of noise `feTurbulence` adds together.
-}
numOctaves : String -> Attribute msg
numOctaves =
    Attribute.attribute "numOctaves"


{-| The number `feTurbulence`'s random noise starts from.
-}
seed : String -> Attribute msg
seed =
    Attribute.attribute "seed"


{-| Whether `feTurbulence` makes its noise tile seamlessly: `"stitch"` or
`"noStitch"`.
-}
stitchTiles : String -> Attribute msg
stitchTiles =
    Attribute.attribute "stitchTiles"


{-| How much `feGaussianBlur` or `feDropShadow` blurs: one number, or one for
x and one for y.
-}
stdDeviation : String -> Attribute msg
stdDeviation =
    Attribute.attribute "stdDeviation"


{-| What `feConvolveMatrix` or `feGaussianBlur` takes to be past the edges of
its input: `"duplicate"`, `"wrap"` or `"none"`.
-}
edgeMode : String -> Attribute msg
edgeMode =
    Attribute.attribute "edgeMode"


{-| The numbers in `feConvolveMatrix`'s matrix, row by row.
-}
kernelMatrix : String -> Attribute msg
kernelMatrix =
    Attribute.attribute "kernelMatrix"


{-| How big a pixel is for `feConvolveMatrix` and the lighting primitives, in
the filter's units.
-}
kernelUnitLength : String -> Attribute msg
kernelUnitLength =
    Attribute.attribute "kernelUnitLength"


{-| The size of `feConvolveMatrix`'s matrix, like `"3"` for 3 by 3.
-}
order : String -> Attribute msg
order =
    Attribute.attribute "order"


{-| What `feConvolveMatrix` divides each result by.
-}
divisor : String -> Attribute msg
divisor =
    Attribute.attribute "divisor"


{-| What `feConvolveMatrix` adds to each result.
-}
bias : String -> Attribute msg
bias =
    Attribute.attribute "bias"


{-| The column of `feConvolveMatrix`'s matrix that's over the pixel being
worked out.
-}
targetX : String -> Attribute msg
targetX =
    Attribute.attribute "targetX"


{-| The row of `feConvolveMatrix`'s matrix that's over the pixel being worked
out.
-}
targetY : String -> Attribute msg
targetY =
    Attribute.attribute "targetY"


{-| Whether `feConvolveMatrix` leaves the alpha channel as it is: `"true"` or
`"false"`.
-}
preserveAlpha : String -> Attribute msg
preserveAlpha =
    Attribute.attribute "preserveAlpha"


{-| How far `feDisplacementMap` moves pixels.
-}
scale : String -> Attribute msg
scale =
    Attribute.attribute "scale"


{-| Which channel of `in2` moves pixels across in `feDisplacementMap`: `"R"`,
`"G"`, `"B"` or `"A"`.
-}
xChannelSelector : String -> Attribute msg
xChannelSelector =
    Attribute.attribute "xChannelSelector"


{-| Which channel of `in2` moves pixels down in `feDisplacementMap`: `"R"`,
`"G"`, `"B"` or `"A"`.
-}
yChannelSelector : String -> Attribute msg
yChannelSelector =
    Attribute.attribute "yChannelSelector"


{-| How far `feMorphology` thickens or thins: one number, or one for x and one
for y.
-}
radius : String -> Attribute msg
radius =
    Attribute.attribute "radius"


{-| The color `feFlood` fills with, and of `feDropShadow`'s shadow.
-}
floodColor : String -> Attribute msg
floodColor =
    Attribute.attribute "flood-color"


{-| How opaque `feFlood`'s fill and `feDropShadow`'s shadow are, from `"0"` to
`"1"`.
-}
floodOpacity : String -> Attribute msg
floodOpacity =
    Attribute.attribute "flood-opacity"


{-| The color of the light for `feDiffuseLighting` and `feSpecularLighting`.
-}
lightingColor : String -> Attribute msg
lightingColor =
    Attribute.attribute "lighting-color"


{-| How much light `feDiffuseLighting`'s surface reflects.
-}
diffuseConstant : String -> Attribute msg
diffuseConstant =
    Attribute.attribute "diffuseConstant"


{-| How much light `feSpecularLighting`'s surface reflects.
-}
specularConstant : String -> Attribute msg
specularConstant =
    Attribute.attribute "specularConstant"


{-| How shiny `feSpecularLighting`'s surface is: the bigger, the sharper the
highlights.
-}
specularExponent : String -> Attribute msg
specularExponent =
    Attribute.attribute "specularExponent"


{-| How high the lighting primitives take the surface to be where the input is
opaque.
-}
surfaceScale : String -> Attribute msg
surfaceScale =
    Attribute.attribute "surfaceScale"


{-| The direction an `feDistantLight` comes from, in degrees, around from the
x axis.
-}
azimuth : String -> Attribute msg
azimuth =
    Attribute.attribute "azimuth"


{-| How high an `feDistantLight` is above the drawing, in degrees.
-}
elevation : String -> Attribute msg
elevation =
    Attribute.attribute "elevation"


{-| How wide an `feSpotLight`'s beam is, in degrees. No light falls outside
it.
-}
limitingConeAngle : String -> Attribute msg
limitingConeAngle =
    Attribute.attribute "limitingConeAngle"


{-| The x coordinate of the point an `feSpotLight` points at.
-}
pointsAtX : String -> Attribute msg
pointsAtX =
    Attribute.attribute "pointsAtX"


{-| The y coordinate of the point an `feSpotLight` points at.
-}
pointsAtY : String -> Attribute msg
pointsAtY =
    Attribute.attribute "pointsAtY"


{-| The z coordinate of the point an `feSpotLight` points at.
-}
pointsAtZ : String -> Attribute msg
pointsAtZ =
    Attribute.attribute "pointsAtZ"


{-| The z coordinate of an `fePointLight` or `feSpotLight`.
-}
z : String -> Attribute msg
z =
    Attribute.attribute "z"


{-| The attribute an animation changes. One that names an `on...` attribute
becomes `""`.
-}
attributeName : String -> Attribute msg
attributeName =
    Attribute.attribute "attributeName"


{-| Whether `attributeName` is an attribute or a CSS property: `"XML"`,
`"CSS"` or `"auto"`. Deprecated.
-}
attributeType : String -> Attribute msg
attributeType =
    Attribute.attribute "attributeType"


{-| When an animation starts, like `"2s"` or `"click"`.
-}
begin : String -> Attribute msg
begin =
    Attribute.attribute "begin"


{-| How long one run of an animation takes, like `"3s"`.
-}
dur : String -> Attribute msg
dur =
    Attribute.attribute "dur"


{-| When an animation ends, like `"10s"` or `"click"`.
-}
end : String -> Attribute msg
end =
    Attribute.attribute "end"


{-| How many times an animation runs, or `"indefinite"`.
-}
repeatCount : String -> Attribute msg
repeatCount =
    Attribute.attribute "repeatCount"


{-| How long an animation keeps repeating, or `"indefinite"`.
-}
repeatDur : String -> Attribute msg
repeatDur =
    Attribute.attribute "repeatDur"


{-| Whether an animation can start again: `"always"`, `"whenNotActive"` or
`"never"`.
-}
restart : String -> Attribute msg
restart =
    Attribute.attribute "restart"


{-| The value an animation starts at. A value that would run script becomes
`""`.
-}
from : String -> Attribute msg
from =
    Attribute.attribute "from"


{-| The value an animation ends at. A value that would run script becomes
`""`.
-}
to : String -> Attribute msg
to =
    Attribute.attribute "to"


{-| How much an animation changes its attribute by. A value that would run
script becomes `""`.
-}
by : String -> Attribute msg
by =
    Attribute.attribute "by"


{-| The values an animation goes through, separated by `;`, or, on `feColorMatrix`,
its matrix.
-}
values : String -> Attribute msg
values =
    Attribute.attribute "values"


{-| When an animation reaches each of its `values`, as fractions of `dur` from
`"0"` to `"1"`, separated by semicolons.
-}
keyTimes : String -> Attribute msg
keyTimes =
    Attribute.attribute "keyTimes"


{-| The curves that ease an animation between its `values`, with `calcMode
"spline"`.
-}
keySplines : String -> Attribute msg
keySplines =
    Attribute.attribute "keySplines"


{-| How far along its path an `animateMotion` is at each of its `keyTimes`,
from `"0"` to `"1"`.
-}
keyPoints : String -> Attribute msg
keyPoints =
    Attribute.attribute "keyPoints"


{-| How an animation goes from one value to the next: `"linear"`,
`"discrete"`, `"paced"` or `"spline"`.
-}
calcMode : String -> Attribute msg
calcMode =
    Attribute.attribute "calcMode"


{-| Whether an animation adds to its attribute's value or replaces it: `"sum"`
or `"replace"`.
-}
additive : String -> Attribute msg
additive =
    Attribute.attribute "additive"


{-| Whether each run of a repeating animation carries on from where the last
one ended: `"sum"` or `"none"`.
-}
accumulate : String -> Attribute msg
accumulate =
    Attribute.attribute "accumulate"


{-| Where an `animateMotion`'s motion starts from. Only `"default"` is
defined.
-}
origin : String -> Attribute msg
origin =
    Attribute.attribute "origin"


{-| The path an `animateMotion` follows, or, on `textPath`, the path its text
follows, written like `d`.
-}
path : String -> Attribute msg
path =
    Attribute.attribute "path"


{-| The extensions the browser must support for the element to show, as URLs
separated by spaces.
-}
requiredExtensions : String -> Attribute msg
requiredExtensions =
    Attribute.attribute "requiredExtensions"


{-| The features the browser must support for the element to show. Removed
from SVG 2, and browsers no longer check it.
-}
requiredFeatures : String -> Attribute msg
requiredFeatures =
    Attribute.attribute "requiredFeatures"


{-| The languages the user must prefer one of for the element to show, like
`"en, fr"`.
-}
systemLanguage : String -> Attribute msg
systemLanguage =
    Attribute.attribute "systemLanguage"


{-| The version of SVG the drawing uses. Browsers ignore it.
-}
version : String -> Attribute msg
version =
    Attribute.attribute "version"
