module ComponentSpec exposing (component, main)

{-| A counter packaged as a custom element, listening for everything a
component can: attributes, a property, its lifecycle and its form. It
subscribes to the "theme" context, and its button sends an event, sets its
form value and turns a state on and off.
-}

import ComponentPorts exposing (fromJorn, toJorn)
import Jorn
import Jorn.Attribute as Attribute
import Jorn.Component as Component
import Jorn.Effect as Effect exposing (Effect)
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Event as Event
import Json.Decode as Decode
import Json.Encode as Encode


type alias Model =
    { count : Int
    , label : Maybe String
    , items : List String
    , theme : String
    , log : List String
    }


type Msg
    = CountChanged Int
    | LabelChanged (Maybe String)
    | ItemsChanged (List String)
    | Increment
    | ThemeChanged String
    | Heard String


main : Jorn.Program () Model Msg
main =
    Jorn.component
        { init = component.init
        , update = component.update
        , view = component.view
        , subscriptions = \_ -> Sub.none
        , options = component.options
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        }


component :
    { init : ( Model, Effect Msg )
    , update : Msg -> Model -> ( Model, Effect Msg )
    , view : Model -> Element Msg
    , options : List (Component.Option Msg)
    }
component =
    { init =
        ( { count = 0, label = Nothing, items = [], theme = "none", log = [ "init" ] }
        , Effect.subscribe "theme" (Decode.map ThemeChanged Decode.string)
        )
    , update = update
    , view = view
    , options =
        [ Component.onAttributeChange "count" (Decode.string |> Decode.andThen count)
        , Component.onAttributeChange "Label" (Decode.map LabelChanged (Decode.nullable Decode.string))
        , Component.onPropertyChange "items" (Decode.map ItemsChanged (Decode.list Decode.string))
        , Component.onConnect (Heard "connect")
        , Component.onDisconnect (Heard "disconnect")
        , Component.onAdopt (Heard "adopt")
        , Component.formAssociated
        , Component.onFormReset (Heard "reset")
        , Component.onFormDisabled
            (\disabled ->
                Heard
                    (if disabled then
                        "disabled"

                     else
                        "enabled"
                    )
            )
        , Component.onFormRestore (\state -> Heard ("restore " ++ state))
        , Component.onFormAutofill (\state -> Heard ("autofill " ++ state))
        , Component.delegatesFocus True
        ]
    }


count : String -> Decode.Decoder Msg
count value =
    case String.toInt value of
        Just n ->
            Decode.succeed (CountChanged n)

        Nothing ->
            Decode.fail "not a number"


update : Msg -> Model -> ( Model, Effect Msg )
update msg model =
    case msg of
        CountChanged n ->
            ( { model | count = n, log = model.log ++ [ "count " ++ String.fromInt n ] }, Effect.none )

        LabelChanged label ->
            ( { model | label = label }, Effect.none )

        ItemsChanged items ->
            ( { model | items = items }, Effect.none )

        Increment ->
            let
                n =
                    model.count + 1
            in
            ( { model | count = n }
            , Effect.batch
                [ Effect.event "changed" (Encode.int n)
                , Component.setFormValue (String.fromInt n)
                , if modBy 2 n == 0 then
                    Component.setPseudoState "even"

                  else
                    Component.removePseudoState "even"
                ]
            )

        ThemeChanged theme ->
            ( { model | theme = theme }, Effect.none )

        Heard what ->
            ( { model | log = model.log ++ [ what ] }, Effect.none )


view : Model -> Element Msg
view model =
    Html.div []
        [ Html.button [ Attribute.id "inc", Component.part "button", Event.onClick Increment ] [ Element.text "+" ]
        , Html.span [ Attribute.id "count" ] [ Element.text (String.fromInt model.count) ]
        , Html.span [ Attribute.id "label" ] [ Element.text (Maybe.withDefault "(none)" model.label) ]
        , Html.span [ Attribute.id "theme" ] [ Element.text model.theme ]
        , Html.ul [ Attribute.id "items" ] (List.map (\item -> Html.li [] [ Element.text item ]) model.items)
        , Component.namedSlot "title" [] [ Element.text "Untitled" ]
        , Component.defaultSlot [] []
        , Html.p [ Attribute.id "log" ] [ Element.text (String.join "|" model.log) ]
        ]
