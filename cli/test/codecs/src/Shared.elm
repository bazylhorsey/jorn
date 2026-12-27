module Shared exposing (Color(..), Forest, Pair, Settings, Shape(..), Status(..), Tree(..), User)

import Dict exposing (Dict)
import Json.Encode
import Set
import Time
import Url


type alias User =
    { name : String
    , age : Int
    , height : Float
    , initial : Char
    , admin : Bool
    , nickname : Maybe String
    , deep : Maybe (Maybe Int)
    , tags : Set.Set String
    , scores : Dict String Int
    , byId : Dict Int String
    , joined : Time.Posix
    , extra : Json.Encode.Value
    , home : Maybe Url.Url
    , position : { x : Float, y : Float }
    , pair : ( Int, String )
    , triple : ( Int, String, Bool )
    , unit : ()
    , favorite : Color
    , result : Result String Int
    , order : Order
    }


type Color
    = Red
    | Green
    | Rgb Int Int Int


type Shape a
    = Circle a
    | Many (List (Shape a))
    | Labelled { label : String, shape : Shape a }


type Tree
    = Node Int Forest


type alias Forest =
    List Tree


type alias Pair a =
    ( a, a )


type alias Settings =
    { pairs : Pair Int, shape : Shape Float, empty : {}, maybeVar : Maybe (Pair (Maybe Int)) }


type Status
    = Active
    | Away String
