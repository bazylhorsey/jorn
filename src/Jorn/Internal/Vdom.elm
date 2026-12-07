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
    , distinct
    , encodeNode
    , encodeOptions
    , facts
    , flatten
    , handler
    , isHandlerName
    , isScriptUrl
    , keep
    , keys
    , map
    , mapAttribute
    , rawKeys
    , retag
    , root
    , safeAttribute
    , safeProperty
    , splitOptions
    , toNode
    , unkey
    , validAttributeName
    , validTag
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



-- NAMES


{-| Whether every browser takes a name for an element. Newer browsers take
almost anything the HTML parser does, while older ones and jsdom take only
XML names, so this is what both take, and what HTML can write: an ASCII
letter, then letters, digits, `-`, `.`, `_` and most non-ASCII characters.
In a namespace, the XML namespace for namespaces and the name `xmlns` are
refused too.

An element whose name fails this isn't built at all, so the page, the HTML
writer and the test helpers all leave it out the same way.

-}
validTag : String -> String -> Bool
validTag namespace tag =
    case String.uncons tag of
        Just ( first, rest ) ->
            Char.isAlpha first
                && String.all (\c -> c /= ':' && nameChar c) rest
                && (namespace == "" || (namespace /= "http://www.w3.org/2000/xmlns/" && tag /= "xmlns"))

        Nothing ->
            False


{-| Whether every browser takes a name for an attribute: an XML name, which
starts with a letter, `_` or `:`, and goes on with letters, digits, `-`, `.`,
`_`, `:` and most non-ASCII characters. Quotes, spaces, `=`, `/`, `<` and `>`
are never in one, so it can always be written in HTML.
-}
validAttributeName : String -> Bool
validAttributeName name =
    case String.uncons name of
        Just ( first, rest ) ->
            nameStartChar first && String.all nameChar rest

        Nothing ->
            False


nameStartChar : Char -> Bool
nameStartChar c =
    let
        code =
            Char.toCode c
    in
    if code < 0x80 then
        Char.isAlpha c || c == '_' || c == ':'

    else
        (code >= 0xC0 && code <= 0xD6)
            || (code >= 0xD8 && code <= 0xF6)
            || (code >= 0xF8 && code <= 0x02FF)
            || (code >= 0x0370 && code <= 0x037D)
            || (code >= 0x037F && code <= 0x1FFF)
            || (code >= 0x200C && code <= 0x200D)
            || (code >= 0x2070 && code <= 0x218F)
            || (code >= 0x2C00 && code <= 0x2FEF)
            || (code >= 0x3001 && code <= 0xD7FF)
            || (code >= 0xF900 && code <= 0xFDCF)
            || (code >= 0xFDF0 && code <= 0xFFFD)
            || (code >= 0x00010000 && code <= 0x000EFFFF)


nameChar : Char -> Bool
nameChar c =
    let
        code =
            Char.toCode c
    in
    if code < 0x80 then
        Char.isAlphaNum c || c == '-' || c == '.' || c == '_' || c == ':'

    else
        nameStartChar c
            || (code == 0xB7)
            || (code >= 0x0300 && code <= 0x036F)
            || (code >= 0x203F && code <= 0x2040)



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
    addFacts attributes Dict.empty Dict.empty Dict.empty


{-| One attribute at a time, with the three dictionaries as arguments rather
than a record to update: every element's attributes go through here, so it's
worth keeping cheap.
-}
addFacts :
    List (Attribute kind msg)
    -> Dict String String
    -> Dict String Value
    -> Dict String ( EventOptions, Decoder (Handler msg) )
    -> Facts msg
addFacts attributes attrs props events =
    case attributes of
        [] ->
            { attrs = attrs, props = props, events = events }

        attribute :: rest ->
            case attribute of
                Attr name value ->
                    addFacts rest (addAttribute name value attrs) props events

                Prop name value ->
                    if name == "innerHTML" || name == "outerHTML" then
                        addFacts rest attrs props events

                    else
                        addFacts rest attrs (Dict.insert name (safeProperty name value) props) events

                On name decoder ->
                    addFacts rest attrs props (Dict.insert name ( defaultOptions, decoder ) events)

                Options _ _ ->
                    case splitOptions attribute of
                        ( options, On name decoder ) ->
                            addFacts rest attrs props (Dict.insert name ( options, decoder ) events)

                        ( _, bare ) ->
                            addFacts (bare :: rest) attrs props events

                NoAttribute ->
                    addFacts rest attrs props events


addAttribute : String -> String -> Dict String String -> Dict String String
addAttribute name value attrs =
    if name == "class" then
        accumulate " " name value attrs

    else if name == "style" then
        accumulate "; " name value attrs

    else if isHandlerName name then
        attrs

    else
        Dict.insert name (safeAttribute name value) attrs


{-| `onclick` and the rest hold JavaScript to run, and so will any handler a
browser adds later.
-}
isHandlerName : String -> Bool
isHandlerName name =
    String.toLower (String.left 2 name) == "on"


{-| Attributes that take a URL the browser can follow or load, and the SVG
animation attributes `from`, `to` and `by`, which can set one.
-}
isUrlName : String -> Bool
isUrlName name =
    case name of
        "action" ->
            True

        "background" ->
            True

        "by" ->
            True

        "cite" ->
            True

        "codebase" ->
            True

        "data" ->
            True

        "dynsrc" ->
            True

        "formaction" ->
            True

        "from" ->
            True

        "href" ->
            True

        "icon" ->
            True

        "longdesc" ->
            True

        "lowsrc" ->
            True

        "manifest" ->
            True

        "ping" ->
            True

        "poster" ->
            True

        "src" ->
            True

        "to" ->
            True

        "xlink:href" ->
            True

        _ ->
            False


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
            isUrlName name && isScriptUrl value


{-| Elements have properties for the URL attributes, like an `a`'s `href`.
-}
safeProperty : String -> Value -> Value
safeProperty name value =
    if isUrlName (String.toLower name) then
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


{-| Classes add up, and so do styles, skipping empty ones.
-}
accumulate : String -> String -> String -> Dict String String -> Dict String String
accumulate separator name value attrs =
    case Dict.get name attrs of
        Nothing ->
            Dict.insert name value attrs

        Just previous ->
            if String.isEmpty value then
                attrs

            else if String.isEmpty previous then
                Dict.insert name value attrs

            else
                Dict.insert name (previous ++ separator ++ value) attrs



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
    distinct (rawKeys children)


{-| Each child's own key, or its number among the children without one, so
far. Keys can repeat. Two lists with the same keys in the same order get the
same keys from `distinct`, and so does the start of one list that begins with
the other: repeats only matter where the keys differ.
-}
rawKeys : List (Element msg) -> List ( String, Element msg )
rawKeys children =
    List.foldl
        (\child ( acc, unkeyed ) ->
            case child of
                Keyed key wrapped ->
                    ( ( key, unkey wrapped ) :: acc, unkeyed )

                _ ->
                    ( ( "\u{0000}" ++ String.fromInt unkeyed, child ) :: acc, unkeyed + 1 )
        )
        ( [], 0 )
        children
        |> Tuple.first
        |> List.reverse


{-| Number the keys that repeat.
-}
distinct : List ( String, Element msg ) -> List ( String, Element msg )
distinct pairs =
    -- Keys rarely repeat, and sorting them is a quick way to check.
    if allDifferent (List.sort (List.map Tuple.first pairs)) then
        pairs

    else
        numberRepeats pairs


allDifferent : List String -> Bool
allDifferent sorted =
    case sorted of
        first :: ((second :: _) as rest) ->
            if first == second then
                False

            else
                allDifferent rest

        _ ->
            True


numberRepeats : List ( String, Element msg ) -> List ( String, Element msg )
numberRepeats pairs =
    let
        step ( raw, child ) acc =
            let
                ( key, occurrence ) =
                    unique acc.seen raw (Maybe.withDefault 1 (Dict.get raw acc.occurrences))
            in
            { pairs = ( key, child ) :: acc.pairs
            , seen = Set.insert key acc.seen
            , occurrences = Dict.insert raw (occurrence + 1) acc.occurrences
            }
    in
    List.foldl step { pairs = [], seen = Set.empty, occurrences = Dict.empty } pairs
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
empty text node, and otherwise they're wrapped in a `jorn-fragment` element
styled `display: contents`, which leaves layout as if the wrapper weren't
there. One child is wrapped too, so a second one coming and going patches the
wrapper instead of replacing the first. A key at the root means nothing and is
dropped.

A memo stands for one node too, so what it builds goes through this as well.

-}
root : Element msg -> Element msg
root html =
    case html of
        Fragment children ->
            case flatten children of
                [] ->
                    Text ""

                children_ ->
                    Element "" "jorn-fragment" Normal [ Attr "style" "display: contents" ] children_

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


{-| Build a new tree's memos, keeping those of the last tree in the same
place with the same dependencies: the very same values, so whatever draws
the tree can tell they're unchanged without looking inside. Children are in
the same place when they're at the same position, or, in a list with keys,
have the same key.
-}
keep : Element msg -> Element msg -> Element msg
keep old new =
    let
        newRoot =
            root new
    in
    Maybe.withDefault newRoot (keepHelp (root old) newRoot)


keepHelp : Element msg -> Element msg -> Maybe (Element msg)
keepHelp old new =
    case ( old, new ) of
        ( Memo oldKey oldView, Memo newKey newView ) ->
            if oldKey == newKey then
                Just old

            else
                Just (keepMemo (root (oldView ())) newKey newView)

        ( Memo _ oldView, _ ) ->
            keepHelp (root (oldView ())) new

        ( _, Memo newKey newView ) ->
            Just (keepMemo old newKey newView)

        ( Element oldNamespace oldTag _ _ oldChildren, Element namespace tag closing attributes children ) ->
            if oldNamespace == namespace && oldTag == tag then
                keepChildren (flatten oldChildren) (flatten children)
                    |> Maybe.map (Element namespace tag closing attributes)

            else
                build new

        _ ->
            build new


keepMemo : Element msg -> String -> (() -> Element msg) -> Element msg
keepMemo old key view =
    let
        built =
            root (view ())

        content =
            Maybe.withDefault built (keepHelp old built)
    in
    Memo key (\() -> content)


keepChildren : List (Element msg) -> List (Element msg) -> Maybe (List (Element msg))
keepChildren old new =
    if List.any isKeyed new then
        let
            byKey =
                Dict.fromList (rawKeys old)
        in
        mergeKept
            (List.map2
                (\( key, _ ) child ->
                    keepKeyed (Dict.get key byKey |> Maybe.withDefault (Text "")) child
                )
                (rawKeys new)
                new
            )
            new

    else
        mergeKept (keepPairs old new []) new


keepKeyed : Element msg -> Element msg -> Maybe (Element msg)
keepKeyed before child =
    case child of
        Keyed key wrapped ->
            keepHelp before wrapped |> Maybe.map (Keyed key)

        _ ->
            keepHelp before child


keepPairs : List (Element msg) -> List (Element msg) -> List (Maybe (Element msg)) -> List (Maybe (Element msg))
keepPairs old new acc =
    case ( old, new ) of
        ( o :: os, n :: ns ) ->
            keepPairs os ns (keepHelp o n :: acc)

        ( [], n :: ns ) ->
            keepPairs [] ns (build n :: acc)

        ( _, [] ) ->
            List.reverse acc


mergeKept : List (Maybe (Element msg)) -> List (Element msg) -> Maybe (List (Element msg))
mergeKept kept children =
    if List.any (\k -> k /= Nothing) (List.map (Maybe.map (\_ -> ())) kept) then
        Just (List.map2 Maybe.withDefault children kept)

    else
        Nothing


isKeyed : Element msg -> Bool
isKeyed element =
    case element of
        Keyed _ _ ->
            True

        _ ->
            False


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


{-| What's empty, or false, is left out, which roughly halves what a patch
that adds elements weighs.
-}
encodeNode : Node -> Value
encodeNode node =
    case node of
        NodeText content ->
            Encode.object [ ( "text", Encode.string content ) ]

        NodeElement r ->
            let
                withContent =
                    case r.html of
                        Just content ->
                            [ ( "html", Encode.string content ) ]

                        Nothing ->
                            if List.isEmpty r.children then
                                []

                            else
                                [ ( "children", Encode.list encodeNode r.children ) ]

                withEvents =
                    if Dict.isEmpty r.events then
                        withContent

                    else
                        ( "events", Encode.dict identity encodeOptions r.events ) :: withContent

                withProps =
                    if Dict.isEmpty r.props then
                        withEvents

                    else
                        ( "props", Encode.dict identity identity r.props ) :: withEvents

                withAttrs =
                    if Dict.isEmpty r.attrs then
                        withProps

                    else
                        ( "attrs", Encode.dict identity Encode.string r.attrs ) :: withProps

                withNamespace =
                    if String.isEmpty r.namespace then
                        withAttrs

                    else
                        ( "namespace", Encode.string r.namespace ) :: withAttrs
            in
            Encode.object (( "tag", Encode.string r.tag ) :: withNamespace)


encodeOptions : EventOptions -> Value
encodeOptions options =
    Encode.object
        (onlyIf options.preventDefault ( "preventDefault", Encode.bool True )
            ++ onlyIf options.stopPropagation ( "stopPropagation", Encode.bool True )
            ++ (if List.isEmpty options.include then
                    []

                else
                    [ ( "include", Encode.list Encode.string options.include ) ]
               )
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
