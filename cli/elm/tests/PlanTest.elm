module PlanTest exposing (suite)

import Cli.Plan as Plan exposing (StepKind(..))
import Dict
import Expect
import Json.Decode as Decode
import Json.Encode as Encode
import Test exposing (Test, describe, test)


described : String -> Result String Plan.Description
described json =
    case Decode.decodeString Decode.value json of
        Ok message ->
            Plan.description "src/Site.elm" message

        Err _ ->
            Err "not JSON"


site : String -> String -> String
site pages assets =
    "{\"site\":{\"url\":\"https://example.com\",\"base\":\"/\",\"pages\":" ++ pages ++ ",\"assets\":" ++ assets ++ "}}"


found : Plan.Facts
found =
    { found = True, folder = False, name = "logo.svg", files = [], holdsOut = False, inOut = False }


planned : String -> String -> Result String Plan.Plan
planned pages assets =
    described (site pages assets)
        |> Result.andThen
            (Plan.plan "build"
                (Dict.fromList
                    [ ( "static/logo.svg", found )
                    , ( "img", { found | folder = True, name = "img", files = [ [ "a.png" ], [ "icons", "b.svg" ] ] } )
                    , ( "build/old.txt", { found | inOut = True } )
                    , ( ".", { found | folder = True, holdsOut = True } )
                    ]
                )
                (Dict.fromList [ ( "src/App.elm", found ), ( "src/start.ts", found ), ( "src/types.d.ts", found ) ])
            )


home : String
home =
    "[{\"path\":\"/\",\"to\":[\"index.html\"]}]"


suite : Test
suite =
    describe "jorn build's plan"
        [ test "lists every file, then jorn.js, and the pages" <|
            \_ ->
                planned home "[{\"copy\":\"img\",\"to\":[\"img\"],\"folder\":true},{\"copy\":\"static/logo.svg\",\"to\":[],\"folder\":true},{\"compile\":\"src/App.elm\",\"to\":[\"app.js\"]},{\"text\":\"x\",\"path\":\"/a.html\",\"to\":[\"a.html\"]}]"
                    |> Result.map (\made -> ( List.map (\step -> ( step.to, step.scan )) made.steps, made.pages ))
                    |> Expect.equal
                        (Ok
                            ( [ ( [ "img", "a.png" ], False )
                              , ( [ "img", "icons", "b.svg" ], True )
                              , ( [ "logo.svg" ], True )
                              , ( [ "app.js" ], False )
                              , ( [ "a.html" ], True )
                              , ( [ "jorn.js" ], False )
                              ]
                            , [ [ "index.html" ] ]
                            )
                        )
        , test "TypeScript compiles by taking its types out, and can import from jorn.js" <|
            \_ ->
                planned home "[{\"compile\":\"src/start.ts\",\"to\":[\"start.js\"]},{\"compile\":\"src/App.elm\",\"to\":[\"app.js\"]}]"
                    |> Result.map (\made -> Encode.encode 0 (Plan.encodePlan made))
                    |> Expect.equal
                        (Ok
                            ("{\"steps\":[{\"to\":[\"start.js\"],\"scan\":true,\"compile\":\"src/start.ts\",\"typescript\":true}"
                                ++ ",{\"to\":[\"app.js\"],\"scan\":false,\"compile\":\"src/App.elm\"}"
                                ++ ",{\"to\":[\"jorn.js\"],\"scan\":false,\"patcher\":true}]"
                                ++ ",\"pages\":[[\"index.html\"]],\"base\":\"/\",\"summary\":\"1 page and 3 other files\"}"
                            )
                        )
        , test "which a declaration file isn't" <|
            \_ ->
                List.map Plan.typeScript [ "src/start.ts", "src/Start.MTS", "src/types.d.ts", "src/App.elm", "src/start.tsx" ]
                    |> Expect.equal [ True, True, False, False, False ]
        , test "two things can't go in one place, even in another case" <|
            \_ ->
                planned "[{\"path\":\"/ABOUT\",\"to\":[\"ABOUT\",\"index.html\"]}]" "[{\"text\":\"x\",\"path\":\"/about/index.html\",\"to\":[\"about\",\"index.html\"]}]"
                    |> Expect.equal (Err "The page /ABOUT and the file /about/index.html both go to ABOUT/index.html.")
        , test "nor can a thing go inside a file" <|
            \_ ->
                planned "[{\"path\":\"/app.js/\",\"to\":[\"app.js\",\"index.html\"]}]" "[{\"compile\":\"src/App.elm\",\"to\":[\"app.js\"]}]"
                    |> Expect.equal (Err "The page /app.js/ goes in app.js, which is a file from src/App.elm.")
        , test "the site has jorn.js" <|
            \_ ->
                planned home "[{\"text\":\"x\",\"path\":\"/jorn.js\",\"to\":[\"jorn.js\"]}]"
                    |> Expect.equal (Err "Jorn's own jorn.js and the file /jorn.js both go to jorn.js.")
        , test "a folder's files are claimed one by one" <|
            \_ ->
                planned home "[{\"copy\":\"img\",\"to\":[],\"folder\":true},{\"text\":\"x\",\"path\":\"/a.png\",\"to\":[\"a.png\"]}]"
                    |> Expect.equal (Err "The file /a.png and img/a.png both go to a.png.")
        , test "a copy needs a file name" <|
            \_ ->
                planned home "[{\"copy\":\"static/logo.svg\",\"to\":[],\"folder\":false}]"
                    |> Expect.equal (Err "The copy of static/logo.svg needs a file name, like \"/logo.svg\".")
        , test "a source has to be there" <|
            \_ ->
                Expect.equal
                    [ planned home "[{\"copy\":\"missing\",\"to\":[\"x\"]}]", planned home "[{\"compile\":\"src/Missing.elm\",\"to\":[\"x.js\"]}]" ]
                    [ Err "There's no missing to copy.", Err "There's no src/Missing.elm to compile." ]
        , test "and outside the folder the build replaces" <|
            \_ ->
                Expect.equal
                    [ planned home "[{\"copy\":\".\",\"to\":[\"x\"]}]", planned home "[{\"copy\":\"build/old.txt\",\"to\":[\"x\"]}]" ]
                    [ Err "The site goes in build, so . can't be copied into it.", Err "build/old.txt is inside build, which jorn build replaces." ]
        , test "an asset jorn build doesn't know is a mistake" <|
            \_ ->
                planned home "[{\"link\":\"x\",\"to\":[\"x\"]}]"
                    |> Expect.equal (Err "The site has an asset jorn build doesn't know: {\"link\":\"x\",\"to\":[\"x\"]}")
        , test "the site's own mistakes are passed on" <|
            \_ ->
                described "{\"error\":\"The page x needs a path from the site's root\"}"
                    |> Expect.equal (Err "The page x needs a path from the site's root")
        , test "and anything else isn't a site" <|
            \_ ->
                let
                    notSite =
                        Err "src/Site.elm didn't send a site. Its main should be Static.site."

                    checked =
                        Result.map (\_ -> ())
                in
                Expect.equal [ checked (described "{}"), checked (described "null"), checked (Plan.rendered "src/Site.elm" (Encode.object [])) ]
                    [ notSite, notSite, notSite ]
        ]
