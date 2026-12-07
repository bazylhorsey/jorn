module Jorn.Internal.Browser exposing (propertiesProperty, rawHtmlProperty, toHtml)

{-| A view in the page, drawn with elm/virtual-dom, the virtual DOM that
elm/html draws with. A program in the page diffs and patches with it, so its
views never pass through `jorn.js` or its port. On a server, and for a server
component, views are diffed by `Jorn.Internal.Patch` and sent as patches
instead.

Elements, attributes and handlers keep the rules they have on the wire: tags
and attribute names that fail the checks of `Jorn.Element` and
`Jorn.Attribute` were never built, classes and styles add up, handler
attributes are dropped, URLs that run script are emptied, and so are
properties that set HTML.

-}

import Jorn.Internal.Message exposing (Message(..), Timing)
import Jorn.Internal.Vdom as Vdom exposing (Attribute(..), Element(..), EventOptions)
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode
import VirtualDom


{-| The view as elm/virtual-dom nodes. Handlers give the runtime's own
messages: a message for `update` now, or one that a debounce or a throttle
may hold back, known by where its element is and the event's name. There's
no `VirtualDom.map` at the root, which would keep elm/virtual-dom from taking
over a page's HTML.
-}
toHtml : Bool -> Element msg -> VirtualDom.Node (Message msg)
toHtml strict element =
    node { strict = strict, prefix = "" } [] (Vdom.root element)


{-| Whether handlers get only the fields they include, and what sets the
handlers in a memo apart from those in others: the memo's dependencies.
-}
type alias Context =
    { strict : Bool
    , prefix : String
    }


{-| `path` is where the element is, last step first. Only handlers with a
debounce or a throttle use it.
-}
node : Context -> List Int -> Element msg -> VirtualDom.Node (Message msg)
node context path element =
    case element of
        Element namespace tag _ attributes children ->
            parent context path namespace tag (facts context path namespace tag attributes) (Vdom.flatten children)

        Text content ->
            VirtualDom.text content

        Keyed _ wrapped ->
            node context path wrapped

        -- A memo the program kept from the last render is the same value
        -- as then, so elm/virtual-dom skips it without building it again.
        -- Handlers inside one are told apart from where the memo starts.
        Memo _ _ ->
            VirtualDom.lazy2 memo context.strict element

        Raw namespace tag attributes content ->
            let
                ( attrs, others ) =
                    facts context path namespace tag attributes
            in
            make namespace tag ( attrs, VirtualDom.property rawHtmlProperty (Encode.string content) :: others ) []

        Fragment _ ->
            node context path (Vdom.root element)


memo : Bool -> Element msg -> VirtualDom.Node (Message msg)
memo strict element =
    case element of
        Memo key view ->
            node { strict = strict, prefix = key } [] (Vdom.root (view ()))

        _ ->
            node { strict = strict, prefix = "" } [] element


{-| The property `jorn.js` sets an element's properties with, all together,
so that one an element won't take, like a read-only one, is reported and
skipped, as the patcher does, instead of stopping the drawing. It also puts
back a field's value or checked state that `update` turned down, and sets a
removed property back to its default.
-}
propertiesProperty : String
propertiesProperty =
    "jornProperties"


{-| The property `jorn.js` sets an element's inner HTML with, since
elm/virtual-dom won't set `innerHTML`. The page only defines it where raw
HTML is allowed.
-}
rawHtmlProperty : String
rawHtmlProperty =
    "jornRawHtml"


parent : Context -> List Int -> String -> String -> ( List (VirtualDom.Attribute (Message msg)), List (VirtualDom.Attribute (Message msg)) ) -> List (Element msg) -> VirtualDom.Node (Message msg)
parent context path namespace tag attributes children =
    if List.any isKeyed children then
        let
            keyed =
                List.indexedMap (\index ( key, child ) -> ( key, node context (index :: path) (Vdom.unkey child) )) (Vdom.rawKeys children)
        in
        if String.isEmpty namespace then
            VirtualDom.keyedNode tag (merge attributes) keyed

        else
            VirtualDom.keyedNodeNS namespace tag (merge attributes) keyed

    else
        make namespace tag attributes (List.indexedMap (\index -> node context (index :: path)) children)


make : String -> String -> ( List (VirtualDom.Attribute (Message msg)), List (VirtualDom.Attribute (Message msg)) ) -> List (VirtualDom.Node (Message msg)) -> VirtualDom.Node (Message msg)
make namespace tag attributes children =
    if String.isEmpty namespace then
        VirtualDom.node tag (merge attributes) children

    else
        VirtualDom.nodeNS namespace tag (merge attributes) children


merge : ( List (VirtualDom.Attribute (Message msg)), List (VirtualDom.Attribute (Message msg)) ) -> List (VirtualDom.Attribute (Message msg))
merge ( attrs, others ) =
    attrs ++ others


isKeyed : Element msg -> Bool
isKeyed element =
    case element of
        Keyed _ _ ->
            True

        _ ->
            False



-- FACTS


{-| An element's attributes, then its properties and handlers. Attributes
come first and in one piece for `class` and `style`, which add up across
the list, as they do on the wire. A later attribute, property or handler of
the same name wins, as elm/virtual-dom does.

`value`, `checked` and `selected` are attributes, so they show in HTML
written on a server, but once someone has typed or clicked, only the
property says what a field shows. So on the fields they belong to, they're
set as properties too, as the patcher in `jorn.js` does.

-}
facts : Context -> List Int -> String -> String -> List (Attribute kind msg) -> ( List (VirtualDom.Attribute (Message msg)), List (VirtualDom.Attribute (Message msg)) )
facts context path namespace tag attributes =
    let
        gathered =
            List.foldl (gather context path (live namespace tag)) { class = "", style = "", attrs = [], props = [], others = [] } attributes

        others =
            if List.isEmpty gathered.props then
                gathered.others

            else
                VirtualDom.property propertiesProperty (Encode.object (List.reverse gathered.props)) :: gathered.others

        withStyle =
            if String.isEmpty gathered.style then
                gathered.attrs

            else
                VirtualDom.attribute "style" gathered.style :: gathered.attrs

        withClass =
            if String.isEmpty gathered.class then
                withStyle

            else
                VirtualDom.attribute "class" gathered.class :: withStyle
    in
    ( List.reverse withClass, List.reverse others )


type alias Gathered msg =
    { class : String
    , style : String
    , attrs : List (VirtualDom.Attribute (Message msg))
    , props : List ( String, Encode.Value )
    , others : List (VirtualDom.Attribute (Message msg))
    }


{-| Which of `value`, `checked` and `selected` an element has as a live
property.
-}
type alias Live =
    { value : Bool, checked : Bool, selected : Bool }


live : String -> String -> Live
live namespace tag =
    if String.isEmpty namespace then
        case tag of
            "input" ->
                { value = True, checked = True, selected = False }

            "textarea" ->
                { value = True, checked = False, selected = False }

            "select" ->
                { value = True, checked = False, selected = False }

            "option" ->
                { value = False, checked = False, selected = True }

            _ ->
                none

    else
        none


none : Live
none =
    { value = False, checked = False, selected = False }


gather : Context -> List Int -> Live -> Attribute kind msg -> Gathered msg -> Gathered msg
gather context path fields attribute acc =
    case attribute of
        Attr "class" value ->
            { acc | class = join " " acc.class value }

        Attr "style" value ->
            { acc | style = join "; " acc.style value }

        Attr name value ->
            if Vdom.isHandlerName name then
                acc

            else
                let
                    added =
                        { acc | attrs = VirtualDom.attribute name (Vdom.safeAttribute name value) :: acc.attrs }
                in
                case name of
                    "value" ->
                        if fields.value then
                            { added | props = ( "value", Encode.string value ) :: added.props }

                        else
                            added

                    "checked" ->
                        if fields.checked then
                            { added | props = ( "checked", Encode.bool True ) :: added.props }

                        else
                            added

                    "selected" ->
                        if fields.selected then
                            { added | props = ( "selected", Encode.bool True ) :: added.props }

                        else
                            added

                    _ ->
                        added

        Prop name value ->
            if name == "innerHTML" || name == "outerHTML" then
                acc

            else
                { acc | props = ( name, Vdom.safeProperty name value ) :: acc.props }

        On name decoder ->
            { acc | others = listener context path name Vdom.defaultOptions decoder :: acc.others }

        Options _ _ ->
            case Vdom.splitOptions attribute of
                ( options, On name decoder ) ->
                    { acc | others = listener context path name options decoder :: acc.others }

                ( _, bare ) ->
                    gather context path fields bare acc

        NoAttribute ->
            acc


join : String -> String -> String -> String
join separator previous value =
    if String.isEmpty value then
        previous

    else if String.isEmpty previous then
        value

    else
        previous ++ separator ++ value



-- HANDLERS


{-| A handler. With `strict`, its decoder gets only the fields its
`include` names, as it would on a server.
-}
listener : Context -> List Int -> String -> EventOptions -> Decoder (Vdom.Handler msg) -> VirtualDom.Attribute (Message msg)
listener context path name options decoder =
    let
        given =
            if context.strict then
                included options.include decoder

            else
                decoder

        handled =
            if options.debounce > 0 || options.throttle > 0 then
                Decode.map
                    (heldBy (context.prefix ++ "/" ++ String.join "." (List.reverse (List.map String.fromInt path)) ++ " " ++ name)
                        { debounce = options.debounce, throttle = options.throttle }
                        options
                    )
                    given

            else
                withOptions options given
    in
    VirtualDom.on name
        (VirtualDom.Custom
            (if context.strict then
                -- Said out loud, as a server would.
                Decode.oneOf [ handled, Decode.map (failed name) (failure given) ]

             else
                handled
            )
        )


failure : Decoder a -> Decoder String
failure decoder =
    Decode.value
        |> Decode.andThen
            (\event ->
                case Decode.decodeValue decoder event of
                    Ok _ ->
                        Decode.fail "decoded"

                    Err error ->
                        Decode.succeed (Decode.errorToString error)
            )


failed : String -> String -> Custom (Message msg)
failed name error =
    { message = Failed ("The \"" ++ name ++ "\" handler failed to decode: " ++ error)
    , stopPropagation = False
    , preventDefault = False
    }


heldBy : String -> Timing -> EventOptions -> Vdom.Handler msg -> Custom (Message msg)
heldBy key timing options answer =
    { message = Held key timing answer.message
    , stopPropagation = answer.stopPropagation || options.stopPropagation
    , preventDefault = answer.preventDefault || options.preventDefault
    }


{-| Decode the event with only the fields at these dotted paths, the way
`jorn.js` sends them from the page to a server.
-}
included : List String -> Decoder a -> Decoder a
included paths decoder =
    Decode.value
        |> Decode.andThen
            (\event ->
                case Decode.decodeValue decoder (pick (List.map (String.split ".") paths) event) of
                    Ok decoded ->
                        Decode.succeed decoded

                    Err problem ->
                        Decode.fail (Decode.errorToString problem)
            )


pick : List (List String) -> Decode.Value -> Decode.Value
pick paths value =
    let
        firsts =
            List.foldr
                (\path acc ->
                    case path of
                        first :: _ ->
                            if List.member first acc then
                                acc

                            else
                                first :: acc

                        [] ->
                            acc
                )
                []
                paths
    in
    Encode.object
        (List.filterMap
            (\field ->
                let
                    rests =
                        List.filterMap
                            (\path ->
                                case path of
                                    first :: rest ->
                                        if first == field then
                                            Just rest

                                        else
                                            Nothing

                                    [] ->
                                        Nothing
                            )
                            paths
                in
                case Decode.decodeValue (Decode.field field Decode.value) value of
                    Ok inner ->
                        if List.member [] rests then
                            Just ( field, inner )

                        else
                            Just ( field, pick rests inner )

                    Err _ ->
                        Nothing
            )
            firsts
        )


type alias Custom msg =
    { message : msg, stopPropagation : Bool, preventDefault : Bool }


{-| The functions handlers are mapped with are top-level ones, never made
anew in a view, so elm/virtual-dom can tell a handler is unchanged and leave
its listener alone.
-}
withOptions : EventOptions -> Decoder (Vdom.Handler msg) -> Decoder (Custom (Message msg))
withOptions options decoder =
    case ( options.preventDefault, options.stopPropagation ) of
        ( False, False ) ->
            Decode.map plain decoder

        ( True, False ) ->
            Decode.map preventing decoder

        ( False, True ) ->
            Decode.map stopping decoder

        ( True, True ) ->
            Decode.map preventingAndStopping decoder


plain : Vdom.Handler msg -> Custom (Message msg)
plain answer =
    { message = Fired answer.message, stopPropagation = answer.stopPropagation, preventDefault = answer.preventDefault }


preventing : Vdom.Handler msg -> Custom (Message msg)
preventing answer =
    { message = Fired answer.message, stopPropagation = answer.stopPropagation, preventDefault = True }


stopping : Vdom.Handler msg -> Custom (Message msg)
stopping answer =
    { message = Fired answer.message, stopPropagation = True, preventDefault = answer.preventDefault }


preventingAndStopping : Vdom.Handler msg -> Custom (Message msg)
preventingAndStopping answer =
    { message = Fired answer.message, stopPropagation = True, preventDefault = True }
