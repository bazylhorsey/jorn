module TrimTest exposing (suite)

import Cli.Trim as Trim
import Expect
import Test exposing (Test, describe, test)


patcher : String
patcher =
    "export function start() { return connect(); }\nexport function stream() {}\nexport function connect() {}\nexport function register() {}\n"


page : String -> Trim.File
page html =
    { name = "index.html", html = True, text = html }


script : String -> String -> Trim.File
script name code =
    { name = name, html = False, text = code }


note : List Trim.File -> String
note files =
    (Trim.trim patcher files).note


suite : Test
suite =
    describe "jorn.js, trimmed to what the site imports"
        [ test "keeps exporting only what pages and scripts import by name" <|
            \_ ->
                Trim.trim patcher
                    [ page "<script type=\"module\">import { start } from '/jorn.js?v=1';</script>"
                    , script "parts.mjs" "export { register as define } from './jorn.js';"
                    ]
                    |> Expect.equal
                        { text = "export function start() { return connect(); }\nfunction stream() {}\nfunction connect() {}\nexport function register() {}\n"
                        , note = "with only what the site imports from it: start, register"
                        }
        , test "reads names across lines, with comments and quotes" <|
            \_ ->
                note [ page "<script>import {\n  start as go, // the app\n  \"stream\" as s\n} from \"../jorn.js\";</script>" ]
                    |> Expect.equal "with only what the site imports from it: start, stream"
        , test "a link's href only fetches it" <|
            \_ ->
                note [ page "<link rel=\"modulepreload\" href=\"/jorn.js\"><script>import { start } from '/jorn.js';</script>" ]
                    |> Expect.equal "with only what the site imports from it: start"
        , test "text that mentions it is only text" <|
            \_ ->
                note [ page "<p>Made with jorn.js</p><script>import { start } from '/jorn.js';</script>" ]
                    |> Expect.equal "with only what the site imports from it: start"
        , test "a > in a quoted attribute doesn't end the tag" <|
            \_ ->
                note [ page "<div title=\"a > b\" data-x='/jorn.js'></div>" ]
                    |> Expect.equal "whole, since index.html loads it without naming what it uses"
        , test "stays whole for import * as" <|
            \_ ->
                note [ page "<script>import * as Jorn from '/jorn.js';</script>" ]
                    |> Expect.equal "whole, since index.html loads it without naming what it uses"
        , test "and for a script's src" <|
            \_ ->
                note [ page "<script type=\"module\" src=\"/jorn.js\"></script>" ]
                    |> Expect.equal "whole, since index.html loads it without naming what it uses"
        , test "and for import()" <|
            \_ ->
                note [ page "<script>import { start } from '/jorn.js';</script>", script "later.js" "import('/jorn.js').then((jorn) => jorn.register);" ]
                    |> Expect.equal "whole, since later.js loads it without naming what it uses"
        , test "and when nothing imports from it" <|
            \_ ->
                note [ page "<p>No scripts</p>" ]
                    |> Expect.equal "whole, since nothing in the site imports from it"
        , test "and when the site imports what it doesn't have" <|
            \_ ->
                note [ page "<script>import { start, hydrate } from '/jorn.js';</script>" ]
                    |> Expect.equal "whole, since the site imports hydrate from it, which it doesn't have"
        , test "and when it exports something other than a function" <|
            \_ ->
                (Trim.trim (patcher ++ "export const version = 2;\n") [ page "<script>import { start } from '/jorn.js';</script>" ]).note
                    |> Expect.equal "whole, since it exports something jorn build can't take out"
        , test "other modules' imports don't count" <|
            \_ ->
                note [ page "<script>import { thing } from './other.js'; import { start } from '/jorn.js';</script>" ]
                    |> Expect.equal "with only what the site imports from it: start"
        ]
