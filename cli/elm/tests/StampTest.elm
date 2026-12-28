module StampTest exposing (suite)

import Cli.Stamp as Stamp
import Dict
import Expect
import Test exposing (Test, describe, test)


hashes : Dict.Dict String String
hashes =
    Dict.fromList [ ( "jorn.js", "aaa" ), ( "style.css", "bbb" ), ( "img/logo.svg", "ccc" ), ( "café/x.js", "ddd" ) ]


suite : Test
suite =
    describe "a compiled script's URLs"
        [ test "a script or stylesheet from the root gets its hash, in any quotes" <|
            \_ ->
                Stamp.stamp "/" hashes "import { start } from \"/jorn.js\";\nconst a = '/style.css', b = `/jorn.js`;"
                    |> Expect.equal { text = "import { start } from \"/jorn.js?v=aaa\";\nconst a = '/style.css?v=bbb', b = `/jorn.js?v=aaa`;", missing = [] }
        , test "in the folder the site is served from" <|
            \_ ->
                Stamp.stamp "/project/" hashes "from \"/project/jorn.js\"; \"/jorn.js\""
                    |> Expect.equal { text = "from \"/project/jorn.js?v=aaa\"; \"/jorn.js\"", missing = [ "/jorn.js" ] }
        , test "an escaped path finds its file" <|
            \_ ->
                Stamp.stamp "/" hashes "'/caf%C3%A9/x.js'"
                    |> Expect.equal { text = "'/caf%C3%A9/x.js?v=ddd'", missing = [] }
        , test "anything else is left as it is" <|
            \_ ->
                let
                    text =
                        "'/img/logo.svg' \"/jorn.js?v=1\" \"../jorn.js\" \"//cdn.example/x.js\" \"/a b.js\" \"/jorn.js' /jorn.js"
                in
                Stamp.stamp "/" hashes text
                    |> Expect.equal { text = text, missing = [] }
        , test "a script or stylesheet the site doesn't have is said once" <|
            \_ ->
                Stamp.stamp "/" hashes "\"/gone.js\" '/gone.js' \"/old.css\""
                    |> .missing
                    |> Expect.equal [ "/gone.js", "/old.css" ]
        ]
