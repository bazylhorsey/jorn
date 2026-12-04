module ComponentTest exposing (suite)

import Expect
import Jorn.Attribute as Attribute
import Jorn.Component as Component
import Jorn.Effect as Effect exposing (Effect)
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Internal.Component as Internal
import Jorn.Internal.Effect exposing (Item(..))
import Json.Decode as Decode
import Json.Encode as Encode
import Test exposing (Test, describe, test)


type alias Model =
    { count : Int, items : List String }


type Msg
    = CountChanged Int
    | ItemsChanged (List String)


options : List (Component.Option Msg)
options =
    [ Component.onAttributeChange "Count"
        (Decode.string
            |> Decode.andThen
                (\value ->
                    case String.toInt value of
                        Just n ->
                            Decode.succeed (CountChanged n)

                        Nothing ->
                            Decode.fail "not a number"
                )
        )
    , Component.onPropertyChange "items" (Decode.map ItemsChanged (Decode.list Decode.string))
    ]


counter : List (Component.Option Msg) -> { init : ( Model, Effect Msg ), update : Msg -> Model -> ( Model, Effect Msg ), view : Model -> Element Msg, options : List (Component.Option Msg) }
counter extra =
    { init = ( { count = 0, items = [] }, Effect.none )
    , update =
        \msg model ->
            case msg of
                CountChanged n ->
                    ( { model | count = n }, Effect.none )

                ItemsChanged items ->
                    ( { model | items = items }, Effect.none )
    , view =
        \model ->
            Html.p [ Component.part "count" ]
                (Element.text (String.fromInt model.count) :: List.map Element.text model.items)
    , options = options ++ extra
    }


instructions : Effect msg -> List String
instructions (Jorn.Internal.Effect.Effect items) =
    List.map
        (\item ->
            case item of
                Client instruction ->
                    Encode.encode 0 instruction

                _ ->
                    "other"
        )
        items


suite : Test
suite =
    describe "Jorn.Component"
        [ describe "view helpers"
            [ test "slots are where the element's children go, with what shows when there are none" <|
                \_ ->
                    Html.div [] [ Component.namedSlot "title" [] [ Element.text "Untitled" ], Component.defaultSlot [] [] ]
                        |> Element.toString
                        |> Expect.equal """<div><slot name="title">Untitled</slot><slot></slot></div>"""
            , test "a child goes in a slot by name" <|
                \_ ->
                    Html.h2 [ Component.slot "title" ] [ Element.text "Hi" ]
                        |> Element.toString
                        |> Expect.equal """<h2 slot="title">Hi</h2>"""
            , test "parts are the names that are on" <|
                \_ ->
                    Html.button [ Component.parts [ ( "tab", True ), ( "selected", False ), ( "first", True ) ] ] []
                        |> Element.toString
                        |> Expect.equal """<button part="tab first"></button>"""
            , test "exportparts passes on parts, renamed or not" <|
                \_ ->
                    Element.element "inner-counter" [ Component.exportparts [ "button", "label: inner-label" ] ] []
                        |> Element.toString
                        |> Expect.equal """<inner-counter exportparts="button, label: inner-label"></inner-counter>"""
            ]
        , describe "effects"
            [ test "form values and states are instructions for the element" <|
                \_ ->
                    Effect.batch
                        [ Component.setFormValue "5"
                        , Component.clearFormValue
                        , Component.setPseudoState "on"
                        , Component.removePseudoState "on"
                        ]
                        |> instructions
                        |> Expect.equal
                            [ """{"effect":"form-value","value":"5"}"""
                            , """{"effect":"form-value","value":null}"""
                            , """{"effect":"state","name":"on","on":true}"""
                            , """{"effect":"state","name":"on","on":false}"""
                            ]
            ]
        , describe "prerender"
            [ test "puts the first view in a declarative shadow root, after the attributes and properties it's given" <|
                \_ ->
                    Component.prerender (counter [])
                        "my-counter"
                        [ Attribute.attribute "count" "5"
                        , Attribute.property "items" (Encode.list Encode.string [ "a", "b" ])
                        , Attribute.attribute "title" "Counter"
                        ]
                        [ Html.span [ Component.slot "title" ] [ Element.text "Hi" ] ]
                        |> Element.toString
                        |> Expect.equal """<my-counter count="5" title="Counter"><template shadowrootmode="open"><p part="count">5ab</p></template><span slot="title">Hi</span></my-counter>"""
            , test "ignores a value the decoder fails on, and keeps the one before" <|
                \_ ->
                    Component.prerender (counter []) "my-counter" [ Attribute.attribute "COUNT" "7", Attribute.attribute "count" "lots" ] []
                        |> Element.toString
                        |> Expect.equal """<my-counter COUNT="7" count="lots"><template shadowrootmode="open"><p part="count">7</p></template></my-counter>"""
            , test "makes a closed shadow root that delegates focus when the options say so" <|
                \_ ->
                    Component.prerender (counter [ Component.openShadowRoot False, Component.delegatesFocus True ]) "my-counter" [] []
                        |> Element.toString
                        |> Expect.equal """<my-counter><template shadowrootdelegatesfocus="" shadowrootmode="closed"><p part="count">0</p></template></my-counter>"""
            , test "escapes text in the view" <|
                \_ ->
                    Component.prerender (counter []) "my-counter" [ Attribute.property "items" (Encode.list Encode.string [ "</template><b>" ]) ] []
                        |> Element.toString
                        |> Expect.equal """<my-counter><template shadowrootmode="open"><p part="count">0&lt;/template&gt;&lt;b&gt;</p></template></my-counter>"""
            ]
        , describe "what the page is told"
            [ test "attribute names in lower case, properties as they are, and the defaults" <|
                \_ ->
                    Internal.describe (Internal.configure options)
                        |> Encode.encode 0
                        |> Expect.equal """{"attributes":["count"],"properties":["items"],"formAssociated":false,"openShadowRoot":true,"delegatesFocus":false,"adoptStyles":true}"""
            , test "the later of two options wins" <|
                \_ ->
                    Internal.describe
                        (Internal.configure
                            [ Component.openShadowRoot False
                            , Component.adoptStyles False
                            , Component.openShadowRoot True
                            , Component.formAssociated
                            , Component.delegatesFocus True
                            ]
                        )
                        |> Encode.encode 0
                        |> Expect.equal """{"attributes":[],"properties":[],"formAssociated":true,"openShadowRoot":true,"delegatesFocus":true,"adoptStyles":false}"""
            ]
        ]
