module Jorn.Internal.Component exposing (Config, Option(..), attributeDecoder, configure, describe, propertyDecoder)

{-| What a component made with `Jorn.component` listens for and how its
element is set up, gathered from its options into one record for the
runtime.

The page needs part of it before any element exists: which attributes to
watch, which properties to define and whether the element takes part in
forms are fixed when the element is defined. So the runtime can describe
the component without starting it (see `describe`).

-}

import Dict exposing (Dict)
import Json.Decode exposing (Decoder)
import Json.Encode as Encode exposing (Value)


type Option msg
    = OnAttributeChange String (Decoder msg)
    | OnPropertyChange String (Decoder msg)
    | OnConnect msg
    | OnDisconnect msg
    | OnAdopt msg
    | OpenShadowRoot Bool
    | AdoptStyles Bool
    | DelegatesFocus Bool
    | FormAssociated
    | OnFormAutofill (String -> msg)
    | OnFormReset msg
    | OnFormRestore (String -> msg)
    | OnFormDisabled (Bool -> msg)


type alias Config msg =
    { attributes : Dict String (Decoder msg)
    , properties : Dict String (Decoder msg)
    , onConnect : Maybe msg
    , onDisconnect : Maybe msg
    , onAdopt : Maybe msg
    , openShadowRoot : Bool
    , adoptStyles : Bool
    , delegatesFocus : Bool
    , formAssociated : Bool
    , onFormAutofill : Maybe (String -> msg)
    , onFormReset : Maybe msg
    , onFormRestore : Maybe (String -> msg)
    , onFormDisabled : Maybe (Bool -> msg)
    }


{-| The options in order, so where two say different things, the later one
wins.
-}
configure : List (Option msg) -> Config msg
configure =
    List.foldl add
        { attributes = Dict.empty
        , properties = Dict.empty
        , onConnect = Nothing
        , onDisconnect = Nothing
        , onAdopt = Nothing
        , openShadowRoot = True
        , adoptStyles = True
        , delegatesFocus = False
        , formAssociated = False
        , onFormAutofill = Nothing
        , onFormReset = Nothing
        , onFormRestore = Nothing
        , onFormDisabled = Nothing
        }


add : Option msg -> Config msg -> Config msg
add option config =
    case option of
        OnAttributeChange name decoder ->
            { config | attributes = Dict.insert name decoder config.attributes }

        OnPropertyChange name decoder ->
            { config | properties = Dict.insert name decoder config.properties }

        OnConnect msg ->
            { config | onConnect = Just msg }

        OnDisconnect msg ->
            { config | onDisconnect = Just msg }

        OnAdopt msg ->
            { config | onAdopt = Just msg }

        OpenShadowRoot open ->
            { config | openShadowRoot = open }

        AdoptStyles adopt ->
            { config | adoptStyles = adopt }

        DelegatesFocus delegates ->
            { config | delegatesFocus = delegates }

        FormAssociated ->
            { config | formAssociated = True }

        OnFormAutofill toMsg ->
            { config | onFormAutofill = Just toMsg }

        OnFormReset msg ->
            { config | onFormReset = Just msg }

        OnFormRestore toMsg ->
            { config | onFormRestore = Just toMsg }

        OnFormDisabled toMsg ->
            { config | onFormDisabled = Just toMsg }


{-| The decoder for an attribute, whose name is case-insensitive.
-}
attributeDecoder : String -> Config msg -> Maybe (Decoder msg)
attributeDecoder name config =
    Dict.get (String.toLower name) config.attributes


propertyDecoder : String -> Config msg -> Maybe (Decoder msg)
propertyDecoder name config =
    Dict.get name config.properties


{-| What the page needs to know to define the component's element, or to
pass on what happens to a `<jorn-server-component>` showing it.
-}
describe : Config msg -> Value
describe config =
    Encode.object
        [ ( "attributes", Encode.list Encode.string (Dict.keys config.attributes) )
        , ( "properties", Encode.list Encode.string (Dict.keys config.properties) )
        , ( "formAssociated", Encode.bool config.formAssociated )
        , ( "openShadowRoot", Encode.bool config.openShadowRoot )
        , ( "delegatesFocus", Encode.bool config.delegatesFocus )
        , ( "adoptStyles", Encode.bool config.adoptStyles )
        ]
