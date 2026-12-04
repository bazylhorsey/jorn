module Jorn.Internal.Vdom exposing
    ( Attribute(..)
    , Closing(..)
    , Element(..)
    , EventOptions
    , Facts
    , Handler
    , Node(..)
    , build
    , defaultOptions
    , encodeNode
    , encodeOptions
    , facts
    , flatten
    , handler
    , keys
    , map
    , mapAttribute
    , retag
    , root
    , toNode
    , unkey
    )

{-| Internal representation. Not exposed from the package, so constructors
stay private while tests and sibling modules can still see them.

`Element` carries decoders (it is what your program builds and what event routing
walks). `Node` is the msg-free projection of it: pure data, safe to serialize,
and what every patch and mount payload is made of.

A `Memo` is a subtree that isn't built until something needs it. Its first
field is its dependencies, encoded as one string, and its second builds it.

-}

import Dict exposing (Dict)
import Json.Decode exposing (Decoder)
import Json.Encode as Encode exposing (Value)
import Set exposing (Set)


type Element msg
    = Element String String Closing (List (Attribute () msg)) (List (Element msg))
      -- namespace, tag, how it closes, attributes, children
    | Raw String String (List (Attribute () msg)) String
      -- namespace, tag, attributes, inner HTML
    | Text String
    | Fragment (List (Element msg))
    | Keyed String (Element msg)
    | Memo String (() -> Element msg)


{-| How an element's tags are written as HTML. Only rendering to a string
cares: the DOM, the diff and the wire are the same for all three.
-}
type Closing
    = Normal
    | Void
    | SelfClosing


{-| An attribute, property or handler. `kind` is only for the compiler, to
keep options on handlers: an attribute in an element's list is `()`, an
option only takes `Never`, and a handler leaves it open, so it fits both.
Everything else is made `()`, so an option can't wrap it.
-}
type Attribute kind msg
    = Attr String String
    | Prop String Value
    | On String (Decoder (Handler msg))
    | Options EventOptions (Attribute kind msg)
    | NoAttribute


{-| The same attribute, of any kind. An option takes a handler as `Never`,
and gives it back open, so it fits in an element's list and inside another
option.
-}
retag : Attribute a msg -> Attribute b msg
retag attribute =
    case attribute of
        Attr name value ->
            Attr name value

        Prop name value ->
            Prop name value

        On name decoder ->
            On name decoder

        Options options wrapped ->
            Options options (retag wrapped)

        NoAttribute ->
            NoAttribute


{-| What a handler makes of one event: its message, and whether to call
`preventDefault` and `stopPropagation` on top of what its options ask for.
Only handlers made with `Event.advanced` decide those per event; every other
handler leaves them `False`.
-}
type alias Handler msg =
    { message : msg
    , preventDefault : Bool
    , stopPropagation : Bool
    }


{-| A handler's answer that only carries a message.
-}
handler : msg -> Handler msg
handler message =
    { message = message, preventDefault = False, stopPropagation = False }


{-| Event options are static on purpose. A server component has to tell the
client up front whether to call preventDefault, because the decision can't
wait for a round trip. `include` lists the dotted event fields the client
must serialize and send back (for example `target.value`). `debounce` and
`throttle` are in milliseconds, 0 for none, and also run in the client, so
dropped events never cross the wire. `advanced` marks a handler that decides
`preventDefault` and `stopPropagation` per event, which the client can only
ask about when the program runs in the same page.

Options wrap the handler they apply to, and options on the same handler merge:
`preventDefault`, `stopPropagation` and `advanced` are true if any of them
asked, `include` is the union of what they asked for, and `debounce` and
`throttle` are the longest asked for. An option wrapped around
anything that isn't a handler is dropped, leaving the attribute as it was.

-}
type alias EventOptions =
    { preventDefault : Bool
    , stopPropagation : Bool
    , include : List String
    , debounce : Int
    , throttle : Int
    , advanced : Bool
    }


defaultOptions : EventOptions
defaultOptions =
    { preventDefault = False, stopPropagation = False, include = [], debounce = 0, throttle = 0, advanced = False }



-- NORMALIZATION


{-| An element's attribute list folded into lookup tables. Later entries win,
except `class` and `style`, which accumulate: classes joined by spaces, like
elm/html, and style declarations joined by semicolons.

Nothing here runs JavaScript, as with elm/html. Attributes named `on...` are
left out, and so are the `innerHTML` and `outerHTML` properties. A
`javascript:` or `data:text/html` URL in an attribute or property that takes a
URL becomes `""`, and so does an SVG animation's value that would set one, or
that would animate an `on...` attribute. Everything reads attributes through
here, so HTML strings, the diff, the wire and event routing all agree. The
client applies the same rules to what it's sent.

Properties named `on...` stay: a property is JSON, which can't be a function,
and a custom element's property can start with those letters.

-}
type alias Facts msg =
    { attrs : Dict String String
    , props : Dict String Value
    , events : Dict String ( EventOptions, Decoder (Handler msg) )
    }


facts : List (Attribute kind msg) -> Facts msg
facts attributes =
    List.foldl addFact { attrs = Dict.empty, props = Dict.empty, events = Dict.empty } attributes


addFact : Attribute kind msg -> Facts msg -> Facts msg
addFact attribute acc =
    let
        ( options, bare ) =
            splitOptions attribute
    in
    case bare of
        Attr "class" value ->
            { acc | attrs = Dict.update "class" (accumulate " " value) acc.attrs }

        Attr "style" value ->
            { acc | attrs = Dict.update "style" (accumulate "; " value) acc.attrs }

        Attr name value ->
            if isHandlerName name then
                acc

            else
                { acc | attrs = Dict.insert name (safeAttribute name value) acc.attrs }

        Prop name value ->
            if name == "innerHTML" || name == "outerHTML" then
                acc

            else
                { acc | props = Dict.insert name (safeProperty name value) acc.props }

        On name decoder ->
            { acc | events = Dict.insert name ( options, decoder ) acc.events }

        Options _ _ ->
            acc

        NoAttribute ->
            acc


{-| `onclick` and the rest hold JavaScript to run, and so will any handler a
browser adds later.
-}
isHandlerName : String -> Bool
isHandlerName name =
    String.toLower (String.left 2 name) == "on"


{-| Attributes that take a URL the browser can follow or load, and the SVG
animation attributes `from`, `to` and `by`, which can set one.
-}
urlNames : Set String
urlNames =
    Set.fromList
        [ "action", "background", "by", "cite", "codebase", "data", "dynsrc", "formaction", "from", "href", "icon", "longdesc", "lowsrc", "manifest", "ping", "poster", "src", "to", "xlink:href" ]


safeAttribute : String -> String -> String
safeAttribute name value =
    if runsScript (String.toLower name) value then
        ""

    else
        value


{-| Whether an attribute's value would run script, by the attribute's
lowercased name. An SVG animation's `values` is a list of values separated by
semicolons, any of which it can set.
-}
runsScript : String -> String -> Bool
runsScript name value =
    case name of
        "values" ->
            List.any isScriptUrl (String.split ";" value)

        "attributename" ->
            isHandlerName (String.trim value)

        _ ->
            Set.member name urlNames && isScriptUrl value


{-| Elements have properties for the URL attributes, like an `a`'s `href`.
-}
safeProperty : String -> Value -> Value
safeProperty name value =
    if Set.member (String.toLower name) urlNames then
        case Json.Decode.decodeValue Json.Decode.string value of
            Ok url ->
                if isScriptUrl url then
                    Encode.string ""

                else
                    value

            Err _ ->
                value

    else
        value


{-| A URL that runs script where it's followed. Browsers ignore control
characters and case in a URL's scheme, so this does too, and spaces with them.
-}
isScriptUrl : String -> Bool
isScriptUrl url =
    let
        scheme =
            String.toLower (schemeOf url "")
    in
    String.startsWith "javascript:" scheme || String.startsWith "data:text/html" scheme


{-| The first 15 characters of a URL that aren't spaces or control
characters, which is enough to tell its scheme, without reading the rest of a
long one.
-}
schemeOf : String -> String -> String
schemeOf rest kept =
    if String.length kept >= 15 then
        kept

    else
        case String.uncons rest of
            Just ( char, more ) ->
                if Char.toCode char <= 0x20 then
                    schemeOf more kept

                else
                    schemeOf more (kept ++ String.fromChar char)

            Nothing ->
                kept


{-| Split an attribute into the options wrapped around it and the attribute
underneath, merging any nesting. Options around anything that isn't a handler
are simply dropped, leaving the attribute itself untouched.
-}
splitOptions : Attribute kind msg -> ( EventOptions, Attribute kind msg )
splitOptions attribute =
    case attribute of
        Options added wrapped ->
            let
                ( nested, bare ) =
                    splitOptions wrapped
            in
            ( combineOptions added nested, bare )

        _ ->
            ( defaultOptions, attribute )


combineOptions : EventOptions -> EventOptions -> EventOptions
combineOptions added options =
    { preventDefault = added.preventDefault || options.preventDefault
    , stopPropagation = added.stopPropagation || options.stopPropagation
    , include = addPaths added.include options.include
    , debounce = max added.debounce options.debounce
    , throttle = max added.throttle options.throttle
    , advanced = added.advanced || options.advanced
    }


addPaths : List String -> List String -> List String
addPaths paths existing =
    List.foldl
        (\path acc ->
            if List.member path acc then
                acc

            else
                acc ++ [ path ]
        )
        existing
        paths


accumulate : String -> String -> Maybe String -> Maybe String
accumulate separator value existing =
    case existing of
        Nothing ->
            Just value

        Just previous ->
            if String.isEmpty value then
                Just previous

            else if String.isEmpty previous then
                Just value

            else
                Just (previous ++ separator ++ value)



-- FRAGMENTS AND KEYS


{-| Splice fragments into the surrounding list of children, at any depth.
Fragments never reach the wire: paths, patches and mounts only ever see the
flattened children.

Keys survive flattening, as a `Keyed` wrapped directly around a child that is
neither a fragment nor keyed itself. A key on a fragment applies to each of
its children, and the outermost key wins.

Most lists need none of this, and those come back as they are, without being
rebuilt.

-}
flatten : List (Element msg) -> List (Element msg)
flatten children =
    if List.any needsSplicing children then
        List.foldr (spliceChild Nothing) [] children

    else
        children


spliceChild : Maybe String -> Element msg -> List (Element msg) -> List (Element msg)
spliceChild key child acc =
    case child of
        Fragment grandchildren ->
            List.foldr (spliceChild key) acc grandchildren

        Keyed inner wrapped ->
            spliceChild (Just (Maybe.withDefault inner key)) wrapped acc

        _ ->
            case key of
                Just k ->
                    Keyed k child :: acc

                Nothing ->
                    child :: acc


needsSplicing : Element msg -> Bool
needsSplicing html =
    case html of
        Fragment _ ->
            True

        Keyed _ (Fragment _) ->
            True

        Keyed _ (Keyed _ _) ->
            True

        _ ->
            False


{-| The child under its key, if it has one.
-}
unkey : Element msg -> Element msg
unkey html =
    case html of
        Keyed _ wrapped ->
            unkey wrapped

        _ ->
            html


{-| A unique key for every child of a flattened list. Children without a key
are numbered among themselves, so the third unkeyed child in one render
matches the third in the next. A key that repeats gets its occurrence number,
so duplicates match in order instead of colliding. Generated keys use control
characters, which keeps them apart from anything a view would use.
-}
keys : List (Element msg) -> List ( String, Element msg )
keys children =
    let
        step child acc =
            let
                ( raw, unkeyed ) =
                    case child of
                        Keyed key _ ->
                            ( key, acc.unkeyed )

                        _ ->
                            ( "\u{0000}" ++ String.fromInt acc.unkeyed, acc.unkeyed + 1 )

                ( key_, occurrence ) =
                    unique acc.seen raw (Maybe.withDefault 1 (Dict.get raw acc.occurrences))
            in
            { pairs = ( key_, unkey child ) :: acc.pairs
            , unkeyed = unkeyed
            , seen = Set.insert key_ acc.seen
            , occurrences = Dict.insert raw (occurrence + 1) acc.occurrences
            }
    in
    List.foldl step { pairs = [], unkeyed = 0, seen = Set.empty, occurrences = Dict.empty } children
        |> .pairs
        |> List.reverse


unique : Set String -> String -> Int -> ( String, Int )
unique seen raw occurrence =
    let
        candidate =
            if occurrence == 1 then
                raw

            else
                raw ++ "\u{0001}" ++ String.fromInt occurrence
    in
    if Set.member candidate seen then
        unique seen raw (occurrence + 1)

    else
        ( candidate, occurrence )


{-| The node a view puts on screen. A view's root is a single node on the
wire, so a fragment at the root needs a stand-in: with no children it's an
empty text node, with one it's that child, and with several they're wrapped in
a `jorn-fragment` element styled `display: contents`, which leaves layout as
if the wrapper weren't there. A key at the root means nothing and is dropped.

A memo stands for one node too, so what it builds goes through this as well.

-}
root : Element msg -> Element msg
root html =
    case html of
        Fragment children ->
            case flatten children of
                [] ->
                    Text ""

                [ only ] ->
                    unkey only

                several ->
                    Element "" "jorn-fragment" Normal [ Attr "style" "display: contents" ] several

        Keyed _ wrapped ->
            root wrapped

        _ ->
            html


{-| Build every memo in a tree, and keep what each one built in its place, so
walking the tree again, to diff it, route an event through it or encode it,
doesn't build them again. `Nothing` when the tree has no memos, so it can stay
as it is.
-}
build : Element msg -> Maybe (Element msg)
build html =
    case html of
        Memo key view ->
            let
                built =
                    root (view ())

                content =
                    Maybe.withDefault built (build built)
            in
            Just (Memo key (\() -> content))

        Element namespace tag closing attributes children ->
            buildAll children
                |> Maybe.map (Element namespace tag closing attributes)

        Fragment children ->
            buildAll children
                |> Maybe.map Fragment

        Keyed key wrapped ->
            build wrapped
                |> Maybe.map (Keyed key)

        Text _ ->
            Nothing

        Raw _ _ _ _ ->
            Nothing


buildAll : List (Element msg) -> Maybe (List (Element msg))
buildAll children =
    let
        ( builtAny, built ) =
            List.foldr
                (\child ( any, acc ) ->
                    case build child of
                        Just b ->
                            ( True, b :: acc )

                        Nothing ->
                            ( any, child :: acc )
                )
                ( False, [] )
                children
    in
    if builtAny then
        Just built

    else
        Nothing



-- PROJECTION


{-| A raw element has `html` and no children. Its content belongs to the
browser, so nothing on the wire ever points inside it.
-}
type Node
    = NodeElement
        { namespace : String
        , tag : String
        , attrs : Dict String String
        , props : Dict String Value
        , events : Dict String EventOptions
        , children : List Node
        , html : Maybe String
        }
    | NodeText String


toNode : Element msg -> Node
toNode html =
    case html of
        Text content ->
            NodeText content

        Fragment _ ->
            toNode (root html)

        Keyed _ wrapped ->
            toNode wrapped

        Memo _ view ->
            toNode (root (view ()))

        Element namespace tag _ attributes children ->
            let
                f =
                    facts attributes
            in
            NodeElement
                { namespace = namespace
                , tag = tag
                , attrs = f.attrs
                , props = f.props
                , events = Dict.map (\_ ( options, _ ) -> options) f.events
                , children = List.map toNode (flatten children)
                , html = Nothing
                }

        Raw namespace tag attributes content ->
            let
                f =
                    facts attributes
            in
            NodeElement
                { namespace = namespace
                , tag = tag
                , attrs = f.attrs
                , props = f.props
                , events = Dict.map (\_ ( options, _ ) -> options) f.events
                , children = []
                , html = Just content
                }


encodeNode : Node -> Value
encodeNode node =
    case node of
        NodeText content ->
            Encode.object [ ( "text", Encode.string content ) ]

        NodeElement r ->
            Encode.object
                [ ( "tag", Encode.string r.tag )
                , ( "namespace", Encode.string r.namespace )
                , ( "attrs", Encode.dict identity Encode.string r.attrs )
                , ( "props", Encode.dict identity identity r.props )
                , ( "events", Encode.dict identity encodeOptions r.events )
                , case r.html of
                    Just content ->
                        ( "html", Encode.string content )

                    Nothing ->
                        ( "children", Encode.list encodeNode r.children )
                ]


encodeOptions : EventOptions -> Value
encodeOptions options =
    Encode.object
        ([ ( "preventDefault", Encode.bool options.preventDefault )
         , ( "stopPropagation", Encode.bool options.stopPropagation )
         , ( "include", Encode.list Encode.string options.include )
         ]
            ++ milliseconds "debounce" options.debounce
            ++ milliseconds "throttle" options.throttle
            ++ onlyIf options.advanced ( "advanced", Encode.bool True )
        )


{-| Left out when unused, so handlers without them look as they always have.
-}
milliseconds : String -> Int -> List ( String, Value )
milliseconds name value =
    onlyIf (value > 0) ( name, Encode.int value )


onlyIf : Bool -> ( String, Value ) -> List ( String, Value )
onlyIf used field =
    if used then
        [ field ]

    else
        []



-- MAPPING


{-| Eager: walks the subtree and wraps every decoder. elm/html makes `map`
lazy with kernel code, which a pure package can't do. A memo is the
exception: mapping it maps what it builds, when it builds it.
-}
map : (a -> b) -> Element a -> Element b
map f html =
    case html of
        Text content ->
            Text content

        Element namespace tag closing attributes children ->
            Element namespace tag closing (List.map (mapAttribute f) attributes) (List.map (map f) children)

        Raw namespace tag attributes content ->
            Raw namespace tag (List.map (mapAttribute f) attributes) content

        Fragment children ->
            Fragment (List.map (map f) children)

        Keyed key wrapped ->
            Keyed key (map f wrapped)

        Memo key view ->
            Memo key (\() -> map f (view ()))


mapAttribute : (a -> b) -> Attribute kind a -> Attribute kind b
mapAttribute f attribute =
    case attribute of
        Attr name value ->
            Attr name value

        Prop name value ->
            Prop name value

        On name decoder ->
            On name (Json.Decode.map (mapHandler f) decoder)

        Options options wrapped ->
            Options options (mapAttribute f wrapped)

        NoAttribute ->
            NoAttribute


mapHandler : (a -> b) -> Handler a -> Handler b
mapHandler f answer =
    { message = f answer.message
    , preventDefault = answer.preventDefault
    , stopPropagation = answer.stopPropagation
    }
