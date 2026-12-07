module Cli.ElmType exposing
    ( Decl(..)
    , Key
    , Ty(..)
    , declRefs
    , expand
    , fullName
    , generics
    , lowerFirst
    , quote
    , refs
    , substitute
    , unique
    , wrap
    )

{-| Elm types as `jorn codecs` reads them, shared by the codecs
(Cli.Codecs) and the migrations between versions of a model
(Cli.Migrations).
-}

import Dict exposing (Dict)
import Json.Encode as Encode
import Set


{-| A type by its module and name, like `( "Types", "Model" )`.
-}
type alias Key =
    ( String, String )


{-| A type as a declaration's body has it, with every name resolved to the
module it comes from.
-}
type Ty
    = Var String
    | Ref Key (List Ty)
    | Record (List ( String, Ty ))
    | Tuple (List Ty)


{-| A type's declaration. `Manual` is a type whose module has an encoder
and a decoder of its own.
-}
type Decl
    = Alias (List String) Ty
    | Custom (List String) (List ( String, List Ty ))
    | Manual (List String)


generics : Decl -> List String
generics decl =
    case decl of
        Alias names _ ->
            names

        Custom names _ ->
            names

        Manual names ->
            names


{-| Every type a type refers to, with the arguments it's given.
-}
refs : Ty -> List Key
refs ty =
    case ty of
        Var _ ->
            []

        Ref key args ->
            key :: List.concatMap refs args

        Record fields ->
            List.concatMap (Tuple.second >> refs) fields

        Tuple items ->
            List.concatMap refs items


{-| Every type a declaration refers to.
-}
declRefs : Decl -> List Key
declRefs decl =
    case decl of
        Alias _ body ->
            refs body

        Custom _ constructors ->
            List.concatMap (Tuple.second >> List.concatMap refs) constructors

        Manual _ ->
            []


{-| A type through its aliases, as far as they go.
-}
expand : Dict Key Decl -> Ty -> Ty
expand found ty =
    case ty of
        Ref key args ->
            case Dict.get key found of
                Just (Alias names body) ->
                    expand found (substitute (Dict.fromList (List.map2 Tuple.pair names args)) body)

                _ ->
                    ty

        _ ->
            ty


substitute : Dict String Ty -> Ty -> Ty
substitute given ty =
    case ty of
        Var name ->
            Dict.get name given |> Maybe.withDefault ty

        Ref key args ->
            Ref key (List.map (substitute given) args)

        Record fields ->
            Record (List.map (Tuple.mapSecond (substitute given)) fields)

        Tuple items ->
            Tuple (List.map (substitute given) items)


lowerFirst : String -> String
lowerFirst name =
    String.toLower (String.left 1 name) ++ String.dropLeft 1 name


fullName : Key -> String
fullName ( module_, name ) =
    module_ ++ "." ++ name


{-| A string as an Elm or JSON string literal.
-}
quote : String -> String
quote text =
    Encode.encode 0 (Encode.string text)


{-| Parentheses around an expression with spaces in it.
-}
wrap : String -> String
wrap expression =
    if String.contains " " expression then
        "(" ++ expression ++ ")"

    else
        expression


unique : List comparable -> List comparable
unique items =
    List.foldl
        (\item ( seen, kept ) ->
            if Set.member item seen then
                ( seen, kept )

            else
                ( Set.insert item seen, kept ++ [ item ] )
        )
        ( Set.empty, [] )
        items
        |> Tuple.second
