module SimulateTest exposing (suite)

import Expect
import Jorn.Attribute as Attribute
import Jorn.Dev.Query as Query
import Jorn.Dev.Simulate as Simulate
import Jorn.Effect as Effect exposing (Effect)
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Event as Event
import Json.Decode as Decode
import Json.Encode as Encode
import Test exposing (Test, describe, test)


type Msg
    = Increment
    | Typed String
    | Signed (List ( String, String ))
    | Saved
    | Pressed String
    | Subscribed Bool
    | Picked String


type alias Model =
    { count : Int, name : String, fields : List ( String, String ), saved : Bool, key : String, subscribed : Bool, plan : String }


counter : Simulate.App () Int Msg
counter =
    Simulate.simple
        { init = 0
        , update =
            \msg count ->
                case msg of
                    Increment ->
                        count + 1

                    _ ->
                        count
        , view =
            \count ->
                Html.div []
                    [ Html.p [ Attribute.attribute "data-test-id" "count" ] [ Element.text (String.fromInt count) ]
                    , Html.button [ Attribute.id "plus", Event.onClick Increment ] [ Element.text "+" ]
                    ]
        }


form : Simulate.App String Model Msg
form =
    Simulate.application
        { init = \name -> ( { count = 0, name = name, fields = [], saved = False, key = "", subscribed = False, plan = "free" }, Effect.none )
        , update = update
        , view = view
        }


update : Msg -> Model -> ( Model, Effect Msg )
update msg model =
    case msg of
        Increment ->
            ( { model | count = model.count + 1 }, Effect.none )

        Typed name ->
            ( { model | name = name }, Effect.focus "name" )

        Signed fields ->
            ( { model | fields = fields }, Effect.client "save" (Encode.list (\( k, v ) -> Encode.string (k ++ "=" ++ v)) fields) )

        Saved ->
            ( { model | saved = True }, Effect.none )

        Pressed key ->
            ( { model | key = key }, Effect.none )

        Subscribed subscribed ->
            ( { model | subscribed = subscribed }, Effect.none )

        Picked plan ->
            ( { model | plan = plan }, Effect.none )


view : Model -> Element Msg
view model =
    Html.form [ Event.onSubmitFields Signed ]
        [ Html.input [ Attribute.id "name", Attribute.value model.name, Event.onInput Typed, Event.onKeydown Pressed ]
        , Html.p [ Attribute.class "greeting" ] [ Element.text ("Hi " ++ model.name) ]
        , Html.input [ Attribute.type_ "checkbox", Attribute.id "news", Attribute.checked model.subscribed, Event.onCheck Subscribed ]
        , Html.select [ Attribute.id "plan", Event.onChange Picked ]
            [ Html.option [ Attribute.value "free" ] [ Element.text "Free" ]
            , Html.option [ Attribute.value "pro" ] [ Element.text "Pro" ]
            ]
        , Html.button [ Event.on "click" (Event.field "detail" Decode.int |> Event.map (\_ -> Increment)) ] [ Element.text "Needs detail" ]
        , if model.saved then
            Html.p [ Attribute.class "saved" ] [ Element.text "Saved" ]

          else
            Element.none
        ]


shownCount : Simulate.Simulation Int Msg -> Maybe String
shownCount simulation =
    Simulate.view simulation
        |> Query.find (Query.element (Query.testId "count"))
        |> Maybe.map Element.toString


plus : Query.Query
plus =
    Query.element (Query.id "plus")


suite : Test
suite =
    describe "Jorn.Dev.Simulate"
        [ test "start shows the first view" <|
            \_ ->
                counter
                    |> Simulate.start ()
                    |> shownCount
                    |> Expect.equal (Just "<p data-test-id=\"count\">0</p>")
        , test "clicks update the model and the view" <|
            \_ ->
                let
                    simulation =
                        counter
                            |> Simulate.start ()
                            |> Simulate.click plus
                            |> Simulate.click plus
                in
                ( Simulate.model simulation, shownCount simulation )
                    |> Expect.equal ( 2, Just "<p data-test-id=\"count\">2</p>" )
        , test "flags reach init" <|
            \_ ->
                form
                    |> Simulate.start "Ada"
                    |> Simulate.view
                    |> Query.has (Query.text "Hi Ada")
                    |> Expect.equal True
        , test "input sends target.value" <|
            \_ ->
                form
                    |> Simulate.start ""
                    |> Simulate.input (Query.element (Query.id "name")) "Joe"
                    |> Simulate.view
                    |> Query.find (Query.element (Query.class "greeting"))
                    |> Maybe.map Element.toString
                    |> Expect.equal (Just "<p class=\"greeting\">Hi Joe</p>")
        , test "typing sends an input for each character, with the text so far" <|
            \_ ->
                let
                    simulation =
                        form
                            |> Simulate.start ""
                            |> Simulate.typing (Query.element (Query.id "name")) "Joe"
                in
                ( Simulate.model simulation |> .name, Simulate.history simulation |> List.map describeEvent )
                    |> Expect.equal
                        ( "Joe"
                        , [ "event input on #name {\"target\":{\"value\":\"J\"}}"
                          , "event input on #name {\"target\":{\"value\":\"Jo\"}}"
                          , "event input on #name {\"target\":{\"value\":\"Joe\"}}"
                          ]
                        )
        , test "change sends target.value" <|
            \_ ->
                form
                    |> Simulate.start ""
                    |> Simulate.change (Query.element (Query.id "plan")) "pro"
                    |> Simulate.model
                    |> .plan
                    |> Expect.equal "pro"
        , test "check sends target.checked" <|
            \_ ->
                form
                    |> Simulate.start ""
                    |> Simulate.check (Query.element (Query.id "news")) True
                    |> Simulate.model
                    |> .subscribed
                    |> Expect.equal True
        , test "submit sends the form's fields" <|
            \_ ->
                form
                    |> Simulate.start ""
                    |> Simulate.submit (Query.element (Query.tag "form")) [ ( "name", "Joe" ), ( "plan", "pro" ) ]
                    |> Simulate.model
                    |> .fields
                    |> Expect.equal [ ( "name", "Joe" ), ( "plan", "pro" ) ]
        , test "event sends any fields" <|
            \_ ->
                form
                    |> Simulate.start ""
                    |> Simulate.event (Query.element (Query.id "name")) "keydown" [ ( "key", Encode.string "Enter" ) ]
                    |> Simulate.model
                    |> .key
                    |> Expect.equal "Enter"
        , test "message stands in for what an effect would bring back" <|
            \_ ->
                form
                    |> Simulate.start ""
                    |> Simulate.message Saved
                    |> Simulate.view
                    |> Query.has (Query.class "saved")
                    |> Expect.equal True
        , test "history lists what happened, oldest first" <|
            \_ ->
                form
                    |> Simulate.start ""
                    |> Simulate.input (Query.element (Query.id "name")) "J"
                    |> Simulate.message Saved
                    |> Simulate.history
                    |> List.map describeEvent
                    |> Expect.equal
                        [ "event input on #name {\"target\":{\"value\":\"J\"}}"
                        , "dispatch Saved"
                        ]
        , describe "problems"
            [ test "an element that isn't there" <|
                \_ ->
                    counter
                        |> Simulate.start ()
                        |> Simulate.click (Query.element (Query.id "minus"))
                        |> problems
                        |> Expect.equal [ ( "EventTargetNotFound", "No element matching #minus" ) ]
            , test "an element without a handler for the event" <|
                \_ ->
                    counter
                        |> Simulate.start ()
                        |> Simulate.input plus "1"
                        |> problems
                        |> Expect.equal [ ( "EventHandlerNotFound", "No input handler on #plus" ) ]
            , test "a handler that can't decode the event" <|
                \_ ->
                    form
                        |> Simulate.start ""
                        |> Simulate.click (Query.element (Query.tag "button"))
                        |> problems
                        |> List.map Tuple.first
                        |> Expect.equal [ "EventDecodeFailed" ]
            , test "leave the model and view as they were" <|
                \_ ->
                    counter
                        |> Simulate.start ()
                        |> Simulate.click plus
                        |> Simulate.click (Query.element (Query.id "minus"))
                        |> Simulate.model
                        |> Expect.equal 1
            , test "can be logged by helpers" <|
                \_ ->
                    counter
                        |> Simulate.start ()
                        |> Simulate.problem { name = "LinkNotFollowed", message = "No href" }
                        |> problems
                        |> Expect.equal [ ( "LinkNotFollowed", "No href" ) ]
            ]
        , describe "event fields"
            [ test "a handler gets the fields it reads" <|
                \_ ->
                    form
                        |> Simulate.start ""
                        |> Simulate.event (Query.element (Query.tag "button")) "click" [ ( "detail", Encode.int 1 ) ]
                        |> Simulate.model
                        |> .count
                        |> Expect.equal 1
            , test "an event the handler ignores is in the history, and isn't a problem" <|
                \_ ->
                    let
                        simulation =
                            Simulate.simple
                                { init = 0
                                , update = \_ count -> count + 1
                                , view =
                                    \_ ->
                                        Html.input
                                            [ Event.on "keydown"
                                                (Event.filterMap
                                                    (\key ->
                                                        if key == "Enter" then
                                                            Just Increment

                                                        else
                                                            Nothing
                                                    )
                                                    Event.key
                                                )
                                            ]
                                }
                                |> Simulate.start ()
                                |> Simulate.event (Query.element (Query.tag "input")) "keydown" [ ( "key", Encode.string "Enter" ) ]
                                |> Simulate.event (Query.element (Query.tag "input")) "keydown" [ ( "key", Encode.string "a" ) ]
                    in
                    ( Simulate.model simulation, Simulate.history simulation |> List.map describeEvent )
                        |> Expect.equal ( 1, [ "event keydown on input {\"key\":\"Enter\"}", "event keydown on input {\"key\":\"a\"}" ] )
            , test "history shows the fields each handler got" <|
                \_ ->
                    let
                        simulation =
                            form
                                |> Simulate.start ""
                                |> Simulate.typing (Query.element (Query.id "name")) "Jo"
                                |> Simulate.event (Query.element (Query.id "name")) "keydown" [ ( "key", Encode.string "Enter" ), ( "code", Encode.string "Enter" ) ]
                                |> Simulate.check (Query.element (Query.id "news")) True
                                |> Simulate.change (Query.element (Query.id "plan")) "pro"
                                |> Simulate.submit (Query.element (Query.tag "form")) [ ( "name", "Jo" ) ]

                        model =
                            Simulate.model simulation
                    in
                    ( ( model.name, model.key ), ( model.subscribed, model.plan, model.fields ), Simulate.history simulation |> List.map describeEvent )
                        |> Expect.equal
                            ( ( "Jo", "Enter" )
                            , ( True, "pro", [ ( "name", "Jo" ) ] )
                            , [ "event input on #name {\"target\":{\"value\":\"J\"}}"
                              , "event input on #name {\"target\":{\"value\":\"Jo\"}}"
                              , "event keydown on #name {\"key\":\"Enter\"}"
                              , "event change on #news {\"target\":{\"checked\":true}}"
                              , "event change on #plan {\"target\":{\"value\":\"pro\"}}"
                              , "event submit on form {\"formFields\":[[\"name\",\"Jo\"]]}"
                              ]
                            )
            , test "a problem names the fields the handler reads" <|
                \_ ->
                    form
                        |> Simulate.start ""
                        |> Simulate.event (Query.element (Query.id "name")) "input" [ ( "data", Encode.string "J" ) ]
                        |> problems
                        |> List.map (Tuple.second >> beforeColon)
                        |> Expect.equal [ "The input handler on #name reads target.value, and couldn't decode the event" ]
            ]
        ]


problems : Simulate.Simulation model msg -> List ( String, String )
problems simulation =
    Simulate.history simulation
        |> List.filterMap
            (\happened ->
                case happened of
                    Simulate.Problem details ->
                        Just ( details.name, details.message )

                    _ ->
                        Nothing
            )


{-| A problem's message up to the decoder's own error.
-}
beforeColon : String -> String
beforeColon message =
    String.split ": " message |> List.head |> Maybe.withDefault message


{-| Events hold queries and JSON, which can't be compared with `==`, so
compare what they print as.
-}
describeEvent : Simulate.Event Msg -> String
describeEvent happened =
    case happened of
        Simulate.Dispatch msg ->
            "dispatch "
                ++ (case msg of
                        Saved ->
                            "Saved"

                        _ ->
                            "something else"
                   )

        Simulate.Event details ->
            "event " ++ details.name ++ " on " ++ Query.toReadableString details.target ++ " " ++ Encode.encode 0 details.data

        Simulate.Problem details ->
            "problem " ++ details.name
