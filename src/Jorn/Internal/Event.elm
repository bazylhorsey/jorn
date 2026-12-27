module Jorn.Internal.Event exposing
    ( Incoming, decoder
    , route, decide, Error(..), errorToString
    , included, pick
    )

{-| Route an event reported by the client back to the handler that produced it.

The runtime routes with this, and `Jorn.ServerComponent.decodeEvent` is the
public face of it.


# Incoming events

@docs Incoming, decoder


# Routing

@docs route, decide, Error, errorToString


# What a server gets

@docs included, pick

-}

import Dict
import Jorn.Element exposing (Element)
import Jorn.Internal.Vdom as Vdom
import Json.Decode as Decode exposing (Decoder, Value)
import Json.Encode as Encode


{-| An event as reported by the client: where it fired, its name, and the
serialized event fields.
-}
type alias Incoming =
    { path : List Int
    , name : String
    , event : Value
    }


{-| Decodes `{"path": [...], "name": "...", "event": {...}}`.
-}
decoder : Decoder Incoming
decoder =
    Decode.map3 Incoming
        (Decode.field "path" (Decode.list Decode.int))
        (Decode.field "name" Decode.string)
        (Decode.field "event" Decode.value)


{-| Why an event didn't become a message. `Ignored` is the one where nothing
went wrong: the handler leaves events like it alone (`Event.filterMap`).
-}
type Error
    = NodeNotFound (List Int)
    | NoHandler (List Int) String
    | DecodeFailed String Decode.Error
    | Ignored String


{-| Find the handler at the event's path and run its decoder on the payload.
-}
route : Incoming -> Element msg -> Result Error msg
route incoming element =
    decide incoming element
        |> Result.map .message


{-| Like `route`, with the rest of the handler's answer: whether it asks to
prevent the event's default and stop its propagation. Only handlers made with
`Event.advanced` ever ask.
-}
decide : Incoming -> Element msg -> Result Error (Vdom.Handler msg)
decide incoming element =
    case find incoming.path (Vdom.root element) of
        Nothing ->
            Err (NodeNotFound incoming.path)

        Just node ->
            case handlerOn incoming.name node of
                Nothing ->
                    Err (NoHandler incoming.path incoming.name)

                Just ( _, handler ) ->
                    Decode.decodeValue handler incoming.event
                        |> Result.mapError
                            (\problem ->
                                if isIgnored problem then
                                    Ignored incoming.name

                                else
                                    DecodeFailed incoming.name problem
                            )


{-| Whether a decoder failed because its handler ignores the event. With several
to choose from, one that read the event and chose to ignore it is enough.
-}
isIgnored : Decode.Error -> Bool
isIgnored problem =
    case problem of
        Decode.Failure reason _ ->
            reason == Vdom.ignored

        Decode.OneOf problems ->
            List.any isIgnored problems

        _ ->
            False


handlerOn : String -> Element msg -> Maybe ( Vdom.EventOptions, Decoder (Vdom.Handler msg) )
handlerOn name node =
    case node of
        Vdom.Element _ _ _ attributes _ ->
            Dict.get name (Vdom.facts attributes).events

        Vdom.Raw _ _ attributes _ ->
            Dict.get name (Vdom.facts attributes).events

        _ ->
            Nothing


{-| The fields the event's handler reads, as dotted paths: all a page
sends a server of the event. `Nothing` when nothing handles it.
-}
included : Incoming -> Element msg -> Maybe (List String)
included incoming element =
    find incoming.path (Vdom.root element)
        |> Maybe.andThen (handlerOn incoming.name)
        |> Maybe.map (\( options, _ ) -> options.include)


{-| Only these dotted fields of an event, in their nesting, the way the page
copies them off an event for a server (`pick` in client/jorn.ts). A field
that isn't there is left out, and so is a path through `__proto__`,
`constructor` or `prototype`. A number in a path also reaches into a list,
as it would in JavaScript, but what it finds goes in an object, under that
number, as the page sends it.
-}
pick : List String -> Value -> Value
pick paths event =
    List.foldl
        (\dotted fields ->
            let
                keys =
                    String.split "." dotted
            in
            if List.any isPrototypeKey keys then
                fields

            else
                case Decode.decodeValue (fieldAt keys) event of
                    Ok value ->
                        insert keys value fields

                    Err _ ->
                        fields
        )
        Dict.empty
        paths
        |> encodePicked


type Picked
    = Field Value
    | Fields (Dict.Dict String Picked)


fieldAt : List String -> Decoder Value
fieldAt keys =
    case keys of
        [] ->
            Decode.value

        key :: rest ->
            case String.toInt key of
                Just index ->
                    Decode.oneOf [ Decode.field key (fieldAt rest), Decode.index index (fieldAt rest) ]

                Nothing ->
                    Decode.field key (fieldAt rest)


{-| Put a field in its place. A later path goes inside an object an earlier
one put there, and replaces anything else, as the page does.
-}
insert : List String -> Value -> Dict.Dict String Picked -> Dict.Dict String Picked
insert keys value fields =
    case keys of
        [] ->
            fields

        [ last ] ->
            Dict.insert last (Field value) fields

        key :: rest ->
            let
                inside =
                    case Dict.get key fields of
                        Just (Fields existing) ->
                            existing

                        Just (Field existing) ->
                            Decode.decodeValue (Decode.dict (Decode.map Field Decode.value)) existing
                                |> Result.withDefault Dict.empty

                        Nothing ->
                            Dict.empty
            in
            Dict.insert key (Fields (insert rest value inside)) fields


encodePicked : Dict.Dict String Picked -> Value
encodePicked =
    Encode.dict identity
        (\picked ->
            case picked of
                Field value ->
                    value

                Fields inside ->
                    encodePicked inside
        )


isPrototypeKey : String -> Bool
isPrototypeKey key =
    key == "__proto__" || key == "constructor" || key == "prototype"


{-| The node at a path. A memo isn't a node of its own: the path goes on
through what it builds, which is already built when the runtime keeps it.
-}
find : List Int -> Element msg -> Maybe (Element msg)
find path element =
    case ( path, element ) of
        ( _, Vdom.Memo _ view ) ->
            find path (Vdom.root (view ()))

        ( [], _ ) ->
            Just element

        ( index :: rest, Vdom.Element _ _ _ _ children ) ->
            if index < 0 then
                Nothing

            else
                Vdom.flatten children
                    |> List.drop index
                    |> List.head
                    |> Maybe.map Vdom.unkey
                    |> Maybe.andThen (find rest)

        _ ->
            Nothing


{-| A readable description, for logs.
-}
errorToString : Error -> String
errorToString error =
    case error of
        NodeNotFound path ->
            "No node at path " ++ pathToString path

        NoHandler path name ->
            "No \"" ++ name ++ "\" handler at path " ++ pathToString path

        DecodeFailed name decodeError ->
            "The \"" ++ name ++ "\" handler failed to decode: " ++ Decode.errorToString decodeError

        Ignored name ->
            "The \"" ++ name ++ "\" handler ignored the event"


pathToString : List Int -> String
pathToString path =
    "[" ++ String.join "," (List.map String.fromInt path) ++ "]"
