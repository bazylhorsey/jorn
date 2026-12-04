module Jorn.Element.Svg exposing
    ( namespace
    , svg, g, defs, symbol, use_, a, switch, marker, mask, pattern, view
    , missingGlyph
    , circle, ellipse, line, path, polygon, polyline, rect
    , text, tspan, textPath
    , image, foreignObject
    , linearGradient, radialGradient, stop
    , clipPath
    , desc, metadata, title
    , animate, animateMotion, animateTransform, mpath, set
    , filter, feBlend, feColorMatrix, feComponentTransfer, feComposite
    , feConvolveMatrix, feDiffuseLighting, feDisplacementMap, feDropShadow
    , feFlood, feFuncA, feFuncB, feFuncG, feFuncR, feGaussianBlur, feImage
    , feMerge, feMergeNode, feMorphology, feOffset, feSpecularLighting, feTile
    , feTurbulence
    , feDistantLight, fePointLight, feSpotLight
    , script, style
    )

{-| One function per SVG element, each in the SVG namespace. Their
attributes are in `Jorn.Attribute.Svg`:

    Svg.svg [ SvgAttr.viewBox "0 0 100 100" ]
        [ Svg.circle [ SvgAttr.cx "50", SvgAttr.cy "50", SvgAttr.r "40" ] [] ]

Anything missing here works through `Jorn.Element.namespaced` with
`namespace`.


# Namespace

@docs namespace


# Containers

@docs svg, g, defs, symbol, use_, a, switch, marker, mask, pattern, view
@docs missingGlyph


# Shapes

@docs circle, ellipse, line, path, polygon, polyline, rect


# Text

`text` here is the SVG `<text>` element. Text nodes still come from `Jorn.Element.text`:

    Svg.text [ Attribute.attribute "x" "10" ] [ Element.text "Hello" ]

@docs text, tspan, textPath


# Graphics

@docs image, foreignObject


# Gradients

@docs linearGradient, radialGradient, stop


# Clipping

@docs clipPath


# Descriptive

@docs desc, metadata, title


# Animation

@docs animate, animateMotion, animateTransform, mpath, set


# Filters

@docs filter, feBlend, feColorMatrix, feComponentTransfer, feComposite
@docs feConvolveMatrix, feDiffuseLighting, feDisplacementMap, feDropShadow
@docs feFlood, feFuncA, feFuncB, feFuncG, feFuncR, feGaussianBlur, feImage
@docs feMerge, feMergeNode, feMorphology, feOffset, feSpecularLighting, feTile
@docs feTurbulence


# Lights

@docs feDistantLight, fePointLight, feSpotLight


# Other

@docs script, style

-}

import Jorn.Attribute exposing (Attribute)
import Jorn.Element exposing (Element)
import Jorn.Internal.Vdom as Vdom


{-| The SVG namespace, `http://www.w3.org/2000/svg`.
-}
namespace : String
namespace =
    "http://www.w3.org/2000/svg"


namespaced : String -> String -> List (Attribute msg) -> List (Element msg) -> Element msg
namespaced ns tag =
    Vdom.Element ns tag Vdom.Normal


{-| `<svg>`, the root of a drawing, or a drawing in another. The same as
`Jorn.Element.Html.svg`.
-}
svg : List (Attribute msg) -> List (Element msg) -> Element msg
svg =
    namespaced namespace "svg"


{-| `<g>`, a group, whose attributes and transform apply to its children.
-}
g : List (Attribute msg) -> List (Element msg) -> Element msg
g =
    namespaced namespace "g"


{-| `<defs>`, elements to use elsewhere, like gradients and symbols, which
aren't drawn where they are.
-}
defs : List (Attribute msg) -> List (Element msg) -> Element msg
defs =
    namespaced namespace "defs"


{-| `<symbol>`, a drawing defined once, with its own `viewBox`, to draw with
`use_`.
-}
symbol : List (Attribute msg) -> List (Element msg) -> Element msg
symbol =
    namespaced namespace "symbol"


{-| `<use>`, a copy of the element its `href` points to, like a `symbol`.
-}
use_ : List (Attribute msg) -> List (Element msg) -> Element msg
use_ =
    namespaced namespace "use"


{-| `<a>`, a link around SVG content, to wherever its `href` points.
-}
a : List (Attribute msg) -> List (Element msg) -> Element msg
a =
    namespaced namespace "a"


{-| `<switch>`, which shows the first of its children whose conditions the
browser meets, like `systemLanguage`.
-}
switch : List (Attribute msg) -> List (Element msg) -> Element msg
switch =
    namespaced namespace "switch"


{-| `<marker>`, a shape, like an arrowhead, drawn at the vertices of the lines
and paths that refer to it with `markerStart`, `markerMid` or `markerEnd`.
-}
marker : List (Attribute msg) -> List (Element msg) -> Element msg
marker =
    namespaced namespace "marker"


{-| `<mask>`, a mask that what refers to it with `mask "url(#id)"` is drawn
through: white shows and black hides.
-}
mask : List (Attribute msg) -> List (Element msg) -> Element msg
mask =
    namespaced namespace "mask"


{-| `<pattern>`, a tile that repeats to fill or stroke the shapes that refer
to it with `"url(#id)"`.
-}
pattern : List (Attribute msg) -> List (Element msg) -> Element msg
pattern =
    namespaced namespace "pattern"


{-| `<view>`, a named view of the drawing, with its own `viewBox`, which a
link opens with `#id`.
-}
view : List (Attribute msg) -> List (Element msg) -> Element msg
view =
    namespaced namespace "view"


{-| `<missing-glyph>`.
-}
missingGlyph : List (Attribute msg) -> List (Element msg) -> Element msg
missingGlyph =
    namespaced namespace "missing-glyph"


{-| `<circle>`, a circle around `cx` and `cy`, with radius `r`.
-}
circle : List (Attribute msg) -> List (Element msg) -> Element msg
circle =
    namespaced namespace "circle"


{-| `<ellipse>`, an ellipse around `cx` and `cy`, with radii `rx` and `ry`.
-}
ellipse : List (Attribute msg) -> List (Element msg) -> Element msg
ellipse =
    namespaced namespace "ellipse"


{-| `<line>`, a straight line from `x1` and `y1` to `x2` and `y2`.
-}
line : List (Attribute msg) -> List (Element msg) -> Element msg
line =
    namespaced namespace "line"


{-| `<path>`, any shape, drawn with the commands in `d`.
-}
path : List (Attribute msg) -> List (Element msg) -> Element msg
path =
    namespaced namespace "path"


{-| `<polygon>`, a closed shape through its `points`.
-}
polygon : List (Attribute msg) -> List (Element msg) -> Element msg
polygon =
    namespaced namespace "polygon"


{-| `<polyline>`, connected straight lines through its `points`, left open.
-}
polyline : List (Attribute msg) -> List (Element msg) -> Element msg
polyline =
    namespaced namespace "polyline"


{-| `<rect>`, a rectangle at `x` and `y`, with a `width` and `height`, and
rounded corners with `rx` and `ry`.
-}
rect : List (Attribute msg) -> List (Element msg) -> Element msg
rect =
    namespaced namespace "rect"


{-| `<text>`, text in the drawing, at `x` and `y`.
-}
text : List (Attribute msg) -> List (Element msg) -> Element msg
text =
    namespaced namespace "text"


{-| `<tspan>`, part of a `text`, placed or styled on its own.
-}
tspan : List (Attribute msg) -> List (Element msg) -> Element msg
tspan =
    namespaced namespace "tspan"


{-| `<textPath>`, text drawn along a path.
-}
textPath : List (Attribute msg) -> List (Element msg) -> Element msg
textPath =
    namespaced namespace "textPath"


{-| `<image>`, an image file, drawn at `x` and `y`.
-}
image : List (Attribute msg) -> List (Element msg) -> Element msg
image =
    namespaced namespace "image"


{-| `<foreignObject>`, content from another namespace, like HTML, in a
drawing.
-}
foreignObject : List (Attribute msg) -> List (Element msg) -> Element msg
foreignObject =
    namespaced namespace "foreignObject"


{-| `<linearGradient>`, a gradient along a line, used as a `fill` or `stroke`
with `"url(#id)"`.
-}
linearGradient : List (Attribute msg) -> List (Element msg) -> Element msg
linearGradient =
    namespaced namespace "linearGradient"


{-| `<radialGradient>`, a gradient that spreads out from a point, used as a
`fill` or `stroke` with `"url(#id)"`.
-}
radialGradient : List (Attribute msg) -> List (Element msg) -> Element msg
radialGradient =
    namespaced namespace "radialGradient"


{-| `<stop>`, a color in a gradient, at its `offset`.
-}
stop : List (Attribute msg) -> List (Element msg) -> Element msg
stop =
    namespaced namespace "stop"


{-| `<clipPath>`, a shape that clips what refers to it with `clipPath
"url(#id)"`, so only what's inside it shows.
-}
clipPath : List (Attribute msg) -> List (Element msg) -> Element msg
clipPath =
    namespaced namespace "clipPath"


{-| `<desc>`, a description of its parent, for accessibility.
-}
desc : List (Attribute msg) -> List (Element msg) -> Element msg
desc =
    namespaced namespace "desc"


{-| `<metadata>`, structured data about the drawing.
-}
metadata : List (Attribute msg) -> List (Element msg) -> Element msg
metadata =
    namespaced namespace "metadata"


{-| `<title>`, a short description of its parent, which browsers show as a
tooltip.
-}
title : List (Attribute msg) -> List (Element msg) -> Element msg
title =
    namespaced namespace "title"


{-| `<animate>`, which animates an attribute of its parent over time.
-}
animate : List (Attribute msg) -> List (Element msg) -> Element msg
animate =
    namespaced namespace "animate"


{-| `<animateMotion>`, which moves its parent along a path.
-}
animateMotion : List (Attribute msg) -> List (Element msg) -> Element msg
animateMotion =
    namespaced namespace "animateMotion"


{-| `<animateTransform>`, which animates its parent's `transform`, like a
rotation.
-}
animateTransform : List (Attribute msg) -> List (Element msg) -> Element msg
animateTransform =
    namespaced namespace "animateTransform"


{-| `<mpath>`, the path an `animateMotion` follows, given by reference.
-}
mpath : List (Attribute msg) -> List (Element msg) -> Element msg
mpath =
    namespaced namespace "mpath"


{-| `<set>`, which sets an attribute of its parent to a value for a while,
without animating it.
-}
set : List (Attribute msg) -> List (Element msg) -> Element msg
set =
    namespaced namespace "set"


{-| `<filter>`, a filter effect made of `fe` primitives, which what refers to
it with `filter "url(#id)"` is drawn through.
-}
filter : List (Attribute msg) -> List (Element msg) -> Element msg
filter =
    namespaced namespace "filter"


{-| `<feBlend>`, a filter primitive that blends two inputs in a blend `mode`.
-}
feBlend : List (Attribute msg) -> List (Element msg) -> Element msg
feBlend =
    namespaced namespace "feBlend"


{-| `<feColorMatrix>`, a filter primitive that transforms colors with a
matrix, or changes their saturation or hue.
-}
feColorMatrix : List (Attribute msg) -> List (Element msg) -> Element msg
feColorMatrix =
    namespaced namespace "feColorMatrix"


{-| `<feComponentTransfer>`, a filter primitive that remaps each channel with
`feFuncR`, `feFuncG`, `feFuncB` and `feFuncA`.
-}
feComponentTransfer : List (Attribute msg) -> List (Element msg) -> Element msg
feComponentTransfer =
    namespaced namespace "feComponentTransfer"


{-| `<feComposite>`, a filter primitive that combines two inputs with a
compositing `operator`.
-}
feComposite : List (Attribute msg) -> List (Element msg) -> Element msg
feComposite =
    namespaced namespace "feComposite"


{-| `<feConvolveMatrix>`, a filter primitive that applies a convolution
matrix, for blurring, sharpening, embossing or finding edges.
-}
feConvolveMatrix : List (Attribute msg) -> List (Element msg) -> Element msg
feConvolveMatrix =
    namespaced namespace "feConvolveMatrix"


{-| `<feDiffuseLighting>`, a filter primitive that lights its input's alpha
channel as a bumpy surface, with diffuse light.
-}
feDiffuseLighting : List (Attribute msg) -> List (Element msg) -> Element msg
feDiffuseLighting =
    namespaced namespace "feDiffuseLighting"


{-| `<feDisplacementMap>`, a filter primitive that moves the pixels of one
input by the colors of another.
-}
feDisplacementMap : List (Attribute msg) -> List (Element msg) -> Element msg
feDisplacementMap =
    namespaced namespace "feDisplacementMap"


{-| `<feDropShadow>`, a filter primitive that adds a drop shadow.
-}
feDropShadow : List (Attribute msg) -> List (Element msg) -> Element msg
feDropShadow =
    namespaced namespace "feDropShadow"


{-| `<feFlood>`, a filter primitive that fills the filter region with
`floodColor`.
-}
feFlood : List (Attribute msg) -> List (Element msg) -> Element msg
feFlood =
    namespaced namespace "feFlood"


{-| `<feFuncA>`, the transfer function for alpha in an `feComponentTransfer`.
-}
feFuncA : List (Attribute msg) -> List (Element msg) -> Element msg
feFuncA =
    namespaced namespace "feFuncA"


{-| `<feFuncB>`, the transfer function for blue in an `feComponentTransfer`.
-}
feFuncB : List (Attribute msg) -> List (Element msg) -> Element msg
feFuncB =
    namespaced namespace "feFuncB"


{-| `<feFuncG>`, the transfer function for green in an `feComponentTransfer`.
-}
feFuncG : List (Attribute msg) -> List (Element msg) -> Element msg
feFuncG =
    namespaced namespace "feFuncG"


{-| `<feFuncR>`, the transfer function for red in an `feComponentTransfer`.
-}
feFuncR : List (Attribute msg) -> List (Element msg) -> Element msg
feFuncR =
    namespaced namespace "feFuncR"


{-| `<feGaussianBlur>`, a filter primitive that blurs by `stdDeviation`.
-}
feGaussianBlur : List (Attribute msg) -> List (Element msg) -> Element msg
feGaussianBlur =
    namespaced namespace "feGaussianBlur"


{-| `<feImage>`, a filter primitive that brings in an image.
-}
feImage : List (Attribute msg) -> List (Element msg) -> Element msg
feImage =
    namespaced namespace "feImage"


{-| `<feMerge>`, a filter primitive that stacks its `feMergeNode` inputs on
top of each other.
-}
feMerge : List (Attribute msg) -> List (Element msg) -> Element msg
feMerge =
    namespaced namespace "feMerge"


{-| `<feMergeNode>`, one input of an `feMerge`.
-}
feMergeNode : List (Attribute msg) -> List (Element msg) -> Element msg
feMergeNode =
    namespaced namespace "feMergeNode"


{-| `<feMorphology>`, a filter primitive that thickens or thins its input.
-}
feMorphology : List (Attribute msg) -> List (Element msg) -> Element msg
feMorphology =
    namespaced namespace "feMorphology"


{-| `<feOffset>`, a filter primitive that moves its input by `dx` and `dy`.
-}
feOffset : List (Attribute msg) -> List (Element msg) -> Element msg
feOffset =
    namespaced namespace "feOffset"


{-| `<feSpecularLighting>`, a filter primitive that lights its input's alpha
channel as a bumpy surface, with shiny highlights.
-}
feSpecularLighting : List (Attribute msg) -> List (Element msg) -> Element msg
feSpecularLighting =
    namespaced namespace "feSpecularLighting"


{-| `<feTile>`, a filter primitive that fills the filter region with copies of
its input.
-}
feTile : List (Attribute msg) -> List (Element msg) -> Element msg
feTile =
    namespaced namespace "feTile"


{-| `<feTurbulence>`, a filter primitive that makes Perlin noise, for textures
like clouds or marble.
-}
feTurbulence : List (Attribute msg) -> List (Element msg) -> Element msg
feTurbulence =
    namespaced namespace "feTurbulence"


{-| `<feDistantLight>`, a light infinitely far away, for the lighting
primitives.
-}
feDistantLight : List (Attribute msg) -> List (Element msg) -> Element msg
feDistantLight =
    namespaced namespace "feDistantLight"


{-| `<fePointLight>`, a light at a point, for the lighting primitives.
-}
fePointLight : List (Attribute msg) -> List (Element msg) -> Element msg
fePointLight =
    namespaced namespace "fePointLight"


{-| `<feSpotLight>`, a spotlight, for the lighting primitives.
-}
feSpotLight : List (Attribute msg) -> List (Element msg) -> Element msg
feSpotLight =
    namespaced namespace "feSpotLight"


{-| Like `Jorn.Element.Html.script`: one the page adds from a view never runs,
and one in a page's HTML does.
-}
script : List (Attribute msg) -> List (Element msg) -> Element msg
script =
    namespaced namespace "script"


{-| `<style>`, CSS written into the drawing.
-}
style : List (Attribute msg) -> List (Element msg) -> Element msg
style =
    namespaced namespace "style"
