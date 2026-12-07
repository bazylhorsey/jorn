module Jorn.Internal.Message exposing (Message(..), Timing)

{-| What a program's `update` gets: something from the page or the server
through the port, a message of its own from a command or a subscription, or,
in the page, one from a handler, straight away or held back by a debounce or
a throttle, or a handler's event that failed to decode. A held message is
known by its handler, and `Expired` is one of its timers ending.
-}

import Json.Encode exposing (Value)


type Message msg
    = FromClient Value
    | Got msg
    | Fired msg
    | Held String Timing msg
    | Expired String Int
    | Failed String


type alias Timing =
    { debounce : Int
    , throttle : Int
    }
