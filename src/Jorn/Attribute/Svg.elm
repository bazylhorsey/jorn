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


{-| -}
cx : String -> Attribute msg
cx =
    Attribute.attribute "cx"


{-| -}
cy : String -> Attribute msg
cy =
    Attribute.attribute "cy"


{-| -}
r : String -> Attribute msg
r =
    Attribute.attribute "r"


{-| -}
rx : String -> Attribute msg
rx =
    Attribute.attribute "rx"


{-| -}
ry : String -> Attribute msg
ry =
    Attribute.attribute "ry"


{-| -}
x : String -> Attribute msg
x =
    Attribute.attribute "x"


{-| -}
y : String -> Attribute msg
y =
    Attribute.attribute "y"


{-| -}
x1 : String -> Attribute msg
x1 =
    Attribute.attribute "x1"


{-| -}
y1 : String -> Attribute msg
y1 =
    Attribute.attribute "y1"


{-| -}
x2 : String -> Attribute msg
x2 =
    Attribute.attribute "x2"


{-| -}
y2 : String -> Attribute msg
y2 =
    Attribute.attribute "y2"


{-| -}
dx : String -> Attribute msg
dx =
    Attribute.attribute "dx"


{-| -}
dy : String -> Attribute msg
dy =
    Attribute.attribute "dy"


{-| -}
d : String -> Attribute msg
d =
    Attribute.attribute "d"


{-| -}
points : String -> Attribute msg
points =
    Attribute.attribute "points"


{-| -}
pathLength : String -> Attribute msg
pathLength =
    Attribute.attribute "pathLength"


{-| -}
viewBox : String -> Attribute msg
viewBox =
    Attribute.attribute "viewBox"


{-| -}
preserveAspectRatio : String -> Attribute msg
preserveAspectRatio =
    Attribute.attribute "preserveAspectRatio"


{-| -}
transform : String -> Attribute msg
transform =
    Attribute.attribute "transform"


{-| -}
transformOrigin : String -> Attribute msg
transformOrigin =
    Attribute.attribute "transform-origin"


{-| -}
fill : String -> Attribute msg
fill =
    Attribute.attribute "fill"


{-| -}
fillOpacity : String -> Attribute msg
fillOpacity =
    Attribute.attribute "fill-opacity"


{-| -}
fillRule : String -> Attribute msg
fillRule =
    Attribute.attribute "fill-rule"


{-| -}
stroke : String -> Attribute msg
stroke =
    Attribute.attribute "stroke"


{-| -}
strokeWidth : String -> Attribute msg
strokeWidth =
    Attribute.attribute "stroke-width"


{-| -}
strokeDasharray : String -> Attribute msg
strokeDasharray =
    Attribute.attribute "stroke-dasharray"


{-| -}
strokeDashoffset : String -> Attribute msg
strokeDashoffset =
    Attribute.attribute "stroke-dashoffset"


{-| -}
strokeLinecap : String -> Attribute msg
strokeLinecap =
    Attribute.attribute "stroke-linecap"


{-| -}
strokeLinejoin : String -> Attribute msg
strokeLinejoin =
    Attribute.attribute "stroke-linejoin"


{-| -}
strokeMiterlimit : String -> Attribute msg
strokeMiterlimit =
    Attribute.attribute "stroke-miterlimit"


{-| -}
strokeOpacity : String -> Attribute msg
strokeOpacity =
    Attribute.attribute "stroke-opacity"


{-| -}
opacity : String -> Attribute msg
opacity =
    Attribute.attribute "opacity"


{-| -}
color : String -> Attribute msg
color =
    Attribute.attribute "color"


{-| -}
paintOrder : String -> Attribute msg
paintOrder =
    Attribute.attribute "paint-order"


{-| -}
vectorEffect : String -> Attribute msg
vectorEffect =
    Attribute.attribute "vector-effect"


{-| -}
display : String -> Attribute msg
display =
    Attribute.attribute "display"


{-| -}
visibility : String -> Attribute msg
visibility =
    Attribute.attribute "visibility"


{-| -}
overflow : String -> Attribute msg
overflow =
    Attribute.attribute "overflow"


{-| -}
cursor : String -> Attribute msg
cursor =
    Attribute.attribute "cursor"


{-| -}
pointerEvents : String -> Attribute msg
pointerEvents =
    Attribute.attribute "pointer-events"


{-| -}
shapeRendering : String -> Attribute msg
shapeRendering =
    Attribute.attribute "shape-rendering"


{-| -}
imageRendering : String -> Attribute msg
imageRendering =
    Attribute.attribute "image-rendering"


{-| -}
textRendering : String -> Attribute msg
textRendering =
    Attribute.attribute "text-rendering"


{-| -}
colorInterpolation : String -> Attribute msg
colorInterpolation =
    Attribute.attribute "color-interpolation"


{-| -}
colorInterpolationFilters : String -> Attribute msg
colorInterpolationFilters =
    Attribute.attribute "color-interpolation-filters"


{-| -}
fontFamily : String -> Attribute msg
fontFamily =
    Attribute.attribute "font-family"


{-| -}
fontSize : String -> Attribute msg
fontSize =
    Attribute.attribute "font-size"


{-| -}
fontSizeAdjust : String -> Attribute msg
fontSizeAdjust =
    Attribute.attribute "font-size-adjust"


{-| -}
fontStretch : String -> Attribute msg
fontStretch =
    Attribute.attribute "font-stretch"


{-| -}
fontStyle : String -> Attribute msg
fontStyle =
    Attribute.attribute "font-style"


{-| -}
fontVariant : String -> Attribute msg
fontVariant =
    Attribute.attribute "font-variant"


{-| -}
fontWeight : String -> Attribute msg
fontWeight =
    Attribute.attribute "font-weight"


{-| -}
fontWidth : String -> Attribute msg
fontWidth =
    Attribute.attribute "font-width"


{-| -}
textAnchor : String -> Attribute msg
textAnchor =
    Attribute.attribute "text-anchor"


{-| -}
textDecoration : String -> Attribute msg
textDecoration =
    Attribute.attribute "text-decoration"


{-| -}
textOverflow : String -> Attribute msg
textOverflow =
    Attribute.attribute "text-overflow"


{-| -}
textLength : String -> Attribute msg
textLength =
    Attribute.attribute "textLength"


{-| -}
lengthAdjust : String -> Attribute msg
lengthAdjust =
    Attribute.attribute "lengthAdjust"


{-| -}
letterSpacing : String -> Attribute msg
letterSpacing =
    Attribute.attribute "letter-spacing"


{-| -}
wordSpacing : String -> Attribute msg
wordSpacing =
    Attribute.attribute "word-spacing"


{-| -}
whiteSpace : String -> Attribute msg
whiteSpace =
    Attribute.attribute "white-space"


{-| -}
writingMode : String -> Attribute msg
writingMode =
    Attribute.attribute "writing-mode"


{-| -}
direction : String -> Attribute msg
direction =
    Attribute.attribute "direction"


{-| -}
unicodeBidi : String -> Attribute msg
unicodeBidi =
    Attribute.attribute "unicode-bidi"


{-| -}
dominantBaseline : String -> Attribute msg
dominantBaseline =
    Attribute.attribute "dominant-baseline"


{-| -}
alignmentBaseline : String -> Attribute msg
alignmentBaseline =
    Attribute.attribute "alignment-baseline"


{-| -}
baselineShift : String -> Attribute msg
baselineShift =
    Attribute.attribute "baseline-shift"


{-| -}
glyphOrientationHorizontal : String -> Attribute msg
glyphOrientationHorizontal =
    Attribute.attribute "glyph-orientation-horizontal"


{-| -}
glyphOrientationVertical : String -> Attribute msg
glyphOrientationVertical =
    Attribute.attribute "glyph-orientation-vertical"


{-| How much to turn each glyph of a `text` or `tspan`, or, on `animateMotion`, how
to turn the element along its path.
-}
rotate : String -> Attribute msg
rotate =
    Attribute.attribute "rotate"


{-| -}
startOffset : String -> Attribute msg
startOffset =
    Attribute.attribute "startOffset"


{-| -}
side : String -> Attribute msg
side =
    Attribute.attribute "side"


{-| -}
spacing : String -> Attribute msg
spacing =
    Attribute.attribute "spacing"


{-| -}
gradientTransform : String -> Attribute msg
gradientTransform =
    Attribute.attribute "gradientTransform"


{-| -}
gradientUnits : String -> Attribute msg
gradientUnits =
    Attribute.attribute "gradientUnits"


{-| -}
spreadMethod : String -> Attribute msg
spreadMethod =
    Attribute.attribute "spreadMethod"


{-| -}
offset : String -> Attribute msg
offset =
    Attribute.attribute "offset"


{-| -}
stopColor : String -> Attribute msg
stopColor =
    Attribute.attribute "stop-color"


{-| -}
stopOpacity : String -> Attribute msg
stopOpacity =
    Attribute.attribute "stop-opacity"


{-| -}
fr : String -> Attribute msg
fr =
    Attribute.attribute "fr"


{-| -}
fx : String -> Attribute msg
fx =
    Attribute.attribute "fx"


{-| -}
fy : String -> Attribute msg
fy =
    Attribute.attribute "fy"


{-| -}
patternContentUnits : String -> Attribute msg
patternContentUnits =
    Attribute.attribute "patternContentUnits"


{-| -}
patternTransform : String -> Attribute msg
patternTransform =
    Attribute.attribute "patternTransform"


{-| -}
patternUnits : String -> Attribute msg
patternUnits =
    Attribute.attribute "patternUnits"


{-| -}
markerStart : String -> Attribute msg
markerStart =
    Attribute.attribute "marker-start"


{-| -}
markerMid : String -> Attribute msg
markerMid =
    Attribute.attribute "marker-mid"


{-| -}
markerEnd : String -> Attribute msg
markerEnd =
    Attribute.attribute "marker-end"


{-| -}
markerHeight : String -> Attribute msg
markerHeight =
    Attribute.attribute "markerHeight"


{-| -}
markerWidth : String -> Attribute msg
markerWidth =
    Attribute.attribute "markerWidth"


{-| -}
markerUnits : String -> Attribute msg
markerUnits =
    Attribute.attribute "markerUnits"


{-| -}
orient : String -> Attribute msg
orient =
    Attribute.attribute "orient"


{-| -}
refX : String -> Attribute msg
refX =
    Attribute.attribute "refX"


{-| -}
refY : String -> Attribute msg
refY =
    Attribute.attribute "refY"


{-| -}
clip : String -> Attribute msg
clip =
    Attribute.attribute "clip"


{-| -}
clipPath : String -> Attribute msg
clipPath =
    Attribute.attribute "clip-path"


{-| -}
clipRule : String -> Attribute msg
clipRule =
    Attribute.attribute "clip-rule"


{-| -}
clipPathUnits : String -> Attribute msg
clipPathUnits =
    Attribute.attribute "clipPathUnits"


{-| -}
mask : String -> Attribute msg
mask =
    Attribute.attribute "mask"


{-| -}
maskContentUnits : String -> Attribute msg
maskContentUnits =
    Attribute.attribute "maskContentUnits"


{-| -}
maskUnits : String -> Attribute msg
maskUnits =
    Attribute.attribute "maskUnits"


{-| -}
filter : String -> Attribute msg
filter =
    Attribute.attribute "filter"


{-| -}
filterUnits : String -> Attribute msg
filterUnits =
    Attribute.attribute "filterUnits"


{-| -}
primitiveUnits : String -> Attribute msg
primitiveUnits =
    Attribute.attribute "primitiveUnits"


{-| The input of a filter primitive: `"SourceGraphic"`, `"SourceAlpha"`, or another
primitive's `result`. `in` is a keyword in Elm.
-}
in_ : String -> Attribute msg
in_ =
    Attribute.attribute "in"


{-| -}
in2 : String -> Attribute msg
in2 =
    Attribute.attribute "in2"


{-| -}
result : String -> Attribute msg
result =
    Attribute.attribute "result"


{-| -}
mode : String -> Attribute msg
mode =
    Attribute.attribute "mode"


{-| -}
operator : String -> Attribute msg
operator =
    Attribute.attribute "operator"


{-| -}
k1 : String -> Attribute msg
k1 =
    Attribute.attribute "k1"


{-| -}
k2 : String -> Attribute msg
k2 =
    Attribute.attribute "k2"


{-| -}
k3 : String -> Attribute msg
k3 =
    Attribute.attribute "k3"


{-| -}
k4 : String -> Attribute msg
k4 =
    Attribute.attribute "k4"


{-| -}
tableValues : String -> Attribute msg
tableValues =
    Attribute.attribute "tableValues"


{-| -}
amplitude : String -> Attribute msg
amplitude =
    Attribute.attribute "amplitude"


{-| -}
exponent : String -> Attribute msg
exponent =
    Attribute.attribute "exponent"


{-| -}
intercept : String -> Attribute msg
intercept =
    Attribute.attribute "intercept"


{-| -}
slope : String -> Attribute msg
slope =
    Attribute.attribute "slope"


{-| -}
baseFrequency : String -> Attribute msg
baseFrequency =
    Attribute.attribute "baseFrequency"


{-| -}
numOctaves : String -> Attribute msg
numOctaves =
    Attribute.attribute "numOctaves"


{-| -}
seed : String -> Attribute msg
seed =
    Attribute.attribute "seed"


{-| -}
stitchTiles : String -> Attribute msg
stitchTiles =
    Attribute.attribute "stitchTiles"


{-| -}
stdDeviation : String -> Attribute msg
stdDeviation =
    Attribute.attribute "stdDeviation"


{-| -}
edgeMode : String -> Attribute msg
edgeMode =
    Attribute.attribute "edgeMode"


{-| -}
kernelMatrix : String -> Attribute msg
kernelMatrix =
    Attribute.attribute "kernelMatrix"


{-| -}
kernelUnitLength : String -> Attribute msg
kernelUnitLength =
    Attribute.attribute "kernelUnitLength"


{-| -}
order : String -> Attribute msg
order =
    Attribute.attribute "order"


{-| -}
divisor : String -> Attribute msg
divisor =
    Attribute.attribute "divisor"


{-| -}
bias : String -> Attribute msg
bias =
    Attribute.attribute "bias"


{-| -}
targetX : String -> Attribute msg
targetX =
    Attribute.attribute "targetX"


{-| -}
targetY : String -> Attribute msg
targetY =
    Attribute.attribute "targetY"


{-| -}
preserveAlpha : String -> Attribute msg
preserveAlpha =
    Attribute.attribute "preserveAlpha"


{-| -}
scale : String -> Attribute msg
scale =
    Attribute.attribute "scale"


{-| -}
xChannelSelector : String -> Attribute msg
xChannelSelector =
    Attribute.attribute "xChannelSelector"


{-| -}
yChannelSelector : String -> Attribute msg
yChannelSelector =
    Attribute.attribute "yChannelSelector"


{-| -}
radius : String -> Attribute msg
radius =
    Attribute.attribute "radius"


{-| -}
floodColor : String -> Attribute msg
floodColor =
    Attribute.attribute "flood-color"


{-| -}
floodOpacity : String -> Attribute msg
floodOpacity =
    Attribute.attribute "flood-opacity"


{-| -}
lightingColor : String -> Attribute msg
lightingColor =
    Attribute.attribute "lighting-color"


{-| -}
diffuseConstant : String -> Attribute msg
diffuseConstant =
    Attribute.attribute "diffuseConstant"


{-| -}
specularConstant : String -> Attribute msg
specularConstant =
    Attribute.attribute "specularConstant"


{-| -}
specularExponent : String -> Attribute msg
specularExponent =
    Attribute.attribute "specularExponent"


{-| -}
surfaceScale : String -> Attribute msg
surfaceScale =
    Attribute.attribute "surfaceScale"


{-| -}
azimuth : String -> Attribute msg
azimuth =
    Attribute.attribute "azimuth"


{-| -}
elevation : String -> Attribute msg
elevation =
    Attribute.attribute "elevation"


{-| -}
limitingConeAngle : String -> Attribute msg
limitingConeAngle =
    Attribute.attribute "limitingConeAngle"


{-| -}
pointsAtX : String -> Attribute msg
pointsAtX =
    Attribute.attribute "pointsAtX"


{-| -}
pointsAtY : String -> Attribute msg
pointsAtY =
    Attribute.attribute "pointsAtY"


{-| -}
pointsAtZ : String -> Attribute msg
pointsAtZ =
    Attribute.attribute "pointsAtZ"


{-| -}
z : String -> Attribute msg
z =
    Attribute.attribute "z"


{-| -}
attributeName : String -> Attribute msg
attributeName =
    Attribute.attribute "attributeName"


{-| -}
attributeType : String -> Attribute msg
attributeType =
    Attribute.attribute "attributeType"


{-| -}
begin : String -> Attribute msg
begin =
    Attribute.attribute "begin"


{-| -}
dur : String -> Attribute msg
dur =
    Attribute.attribute "dur"


{-| -}
end : String -> Attribute msg
end =
    Attribute.attribute "end"


{-| -}
repeatCount : String -> Attribute msg
repeatCount =
    Attribute.attribute "repeatCount"


{-| -}
repeatDur : String -> Attribute msg
repeatDur =
    Attribute.attribute "repeatDur"


{-| -}
restart : String -> Attribute msg
restart =
    Attribute.attribute "restart"


{-| -}
from : String -> Attribute msg
from =
    Attribute.attribute "from"


{-| -}
to : String -> Attribute msg
to =
    Attribute.attribute "to"


{-| -}
by : String -> Attribute msg
by =
    Attribute.attribute "by"


{-| The values an animation goes through, separated by `;`, or, on `feColorMatrix`,
its matrix.
-}
values : String -> Attribute msg
values =
    Attribute.attribute "values"


{-| -}
keyTimes : String -> Attribute msg
keyTimes =
    Attribute.attribute "keyTimes"


{-| -}
keySplines : String -> Attribute msg
keySplines =
    Attribute.attribute "keySplines"


{-| -}
keyPoints : String -> Attribute msg
keyPoints =
    Attribute.attribute "keyPoints"


{-| -}
calcMode : String -> Attribute msg
calcMode =
    Attribute.attribute "calcMode"


{-| -}
additive : String -> Attribute msg
additive =
    Attribute.attribute "additive"


{-| -}
accumulate : String -> Attribute msg
accumulate =
    Attribute.attribute "accumulate"


{-| -}
origin : String -> Attribute msg
origin =
    Attribute.attribute "origin"


{-| The path an `animateMotion` follows, or, on `textPath`, the path its text
follows, written like `d`.
-}
path : String -> Attribute msg
path =
    Attribute.attribute "path"


{-| -}
requiredExtensions : String -> Attribute msg
requiredExtensions =
    Attribute.attribute "requiredExtensions"


{-| -}
requiredFeatures : String -> Attribute msg
requiredFeatures =
    Attribute.attribute "requiredFeatures"


{-| -}
systemLanguage : String -> Attribute msg
systemLanguage =
    Attribute.attribute "systemLanguage"


{-| -}
version : String -> Attribute msg
version =
    Attribute.attribute "version"
