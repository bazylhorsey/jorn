module Jorn.Internal.Effect exposing (Effect(..), Item(..), map)

{-| Effects as plain data, so `update` stays pure and the runtime decides
where each one runs.

`Client` instructions go to the patcher with the next batch of patches, as
JSON, because they have to happen after the DOM has caught up: focusing an
input only works once the input exists. A `Call` goes the same way, and the
runtime numbers it and keeps the function that turns the page's answer into
a message. `Navigate` instructions go to the page straight away, since the
address has to change before the program hears about it.

Contexts go to the patcher too, and the runtime keeps what the program
provides and the decoders of what it subscribes to, so it can send the page
all of them with the whole view, and decode the values the page sends back.

-}

import Json.Decode as Decode exposing (Decoder)
import Json.Encode exposing (Value)


type Effect msg
    = Effect (List (Item msg))


type Item msg
    = Command (Cmd msg)
    | Client Value
    | Call String Value (Value -> msg)
    | Navigate Value
    | BeforePaint msg
    | AfterPaint msg
    | Provide String Value
    | Subscribe String (Decoder msg)
    | Unsubscribe String


map : (a -> b) -> Effect a -> Effect b
map f (Effect items) =
    Effect (List.map (mapItem f) items)


mapItem : (a -> b) -> Item a -> Item b
mapItem f item =
    case item of
        Command cmd ->
            Command (Cmd.map f cmd)

        Client instruction ->
            Client instruction

        Call name payload answer ->
            Call name payload (answer >> f)

        Navigate instruction ->
            Navigate instruction

        BeforePaint msg ->
            BeforePaint (f msg)

        AfterPaint msg ->
            AfterPaint (f msg)

        Provide key value ->
            Provide key value

        Subscribe key decoder ->
            Subscribe key (Decode.map f decoder)

        Unsubscribe key ->
            Unsubscribe key
