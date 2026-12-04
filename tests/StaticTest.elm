module StaticTest exposing (suite)

import Dict
import Expect
import Jorn.Attribute as Attr
import Jorn.Element as Element
import Jorn.Element.Html as Html
import Jorn.Internal.Static as Build
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Jorn.Static"
        [ paths
        , hashes
        ]


paths : Test
paths =
    describe "paths become file names"
        [ test "the root" <|
            \_ -> Build.sitePath "the page /" "/" |> Expect.equal (Ok [])
        , test "folders, with or without a slash at the end" <|
            \_ ->
                [ Build.sitePath "the page /a/b" "/a/b", Build.sitePath "the page /a/b/" "/a/b/" ]
                    |> Expect.equal [ Ok [ "a", "b" ], Ok [ "a", "b" ] ]
        , test "escapes are decoded" <|
            \_ -> Build.sitePath "the page /caf%C3%A9/" "/caf%C3%A9/" |> Expect.equal (Ok [ "café" ])
        , test "a path that isn't from the root" <|
            \_ ->
                Build.sitePath "the file robots.txt" "robots.txt"
                    |> Expect.equal (Err "The file robots.txt needs a path from the site's root, which starts with one /, not \"robots.txt\".")
        , test "another host's path" <|
            \_ -> Build.sitePath "the page //x" "//x" |> isErr
        , test "a query, a fragment or a backslash" <|
            \_ ->
                [ "/a?b", "/a#b", "/a\\b" ]
                    |> List.map (\path -> Build.sitePath "the file" path)
                    |> List.map (Result.mapError (String.contains "has a path with a query, a fragment or a backslash"))
                    |> Expect.equal [ Err True, Err True, Err True ]
        , test "a path that would leave the site" <|
            \_ ->
                [ "/a/../../x", "/./a", "/a//b", "/%2E%2E/x", "/a%2Fb", "/%E0%A4%A" ]
                    |> List.map (\path -> Build.sitePath "the page" path)
                    |> List.map (Result.mapError (String.contains "would leave the site, or has an empty part"))
                    |> Expect.equal [ Err True, Err True, Err True, Err True, Err True, Err True ]
        ]


hashes : Test
hashes =
    let
        stamp =
            Build.version "/project/"
                (Dict.fromList [ ( "app.js", "abc" ), ( "style.css", "def" ), ( "café.mjs", "ghi" ), ( "logo.svg", "jkl" ) ])

        page view =
            Build.stampedDocument stamp view
    in
    describe "hashes in URLs"
        [ test "scripts and stylesheets get their hash" <|
            \_ ->
                page
                    (Html.html []
                        [ Html.link [ Attr.rel "stylesheet", Attr.href "/project/style.css" ]
                        , Html.script [ Attr.src "/project/app.js" ] []
                        , Html.script [ Attr.src "/project/caf%C3%A9.mjs" ] []
                        ]
                    )
                    |> Expect.equal
                        ( "<!doctype html><html><link href=\"/project/style.css?v=def\" rel=\"stylesheet\"><script src=\"/project/app.js?v=abc\"></script><script src=\"/project/caf%C3%A9.mjs?v=ghi\"></script></html>"
                        , []
                        )
        , test "paths in quotes in inline scripts and styles" <|
            \_ ->
                page
                    (Html.div []
                        [ Html.script [] [ Element.text "import '/project/app.js'; import(\"/project/app.js\"); `/project/app.js`; '/project/app.js x'; \"/project/app.js'" ]
                        , Html.style [] [ Element.text "@import \"/project/style.css\";" ]
                        ]
                    )
                    |> Tuple.first
                    |> Expect.equal "<!doctype html><div><script>import '/project/app.js?v=abc'; import(\"/project/app.js?v=abc\"); `/project/app.js?v=abc`; '/project/app.js x'; \"/project/app.js'</script><style>@import \"/project/style.css?v=def\";</style></div>"
        , test "everything else stays as it is" <|
            \_ ->
                page
                    (Html.div []
                        [ Html.p [] [ Element.text "\"/project/app.js\"" ]
                        , Html.img [ Attr.src "/project/logo.svg" ]
                        , Html.a [ Attr.href "https://example.com/project/app.js" ] []
                        , Html.a [ Attr.href "/project/app.js?x=1" ] []
                        , Html.a [ Attr.href "/project/" ] []
                        , Html.div [ Attr.title "/project/app.js" ] []
                        , Element.unsafeRawHtml "" "div" [] "<script src=\"/project/app.js\"></script>"
                        ]
                    )
                    |> Expect.equal
                        ( "<!doctype html><div><p>\"/project/app.js\"</p><img src=\"/project/logo.svg\"><a href=\"https://example.com/project/app.js\"></a><a href=\"/project/app.js?x=1\"></a><a href=\"/project/\"></a><div title=\"/project/app.js\"></div><div><script src=\"/project/app.js\"></script></div></div>"
                        , []
                        )
        , test "a script or stylesheet the site doesn't have is reported once" <|
            \_ ->
                page
                    (Html.div []
                        [ Html.script [ Attr.src "/project/missing.js" ] []
                        , Html.link [ Attr.href "/style.css" ]
                        , Html.script [] [ Element.text "import '/project/missing.js';" ]
                        ]
                    )
                    |> Tuple.second
                    |> Expect.equal [ "/project/missing.js", "/style.css" ]
        , test "inside memos and keyed children" <|
            \_ ->
                page (Html.div [] [ Element.memo [] (\_ -> Html.script [ Attr.src "/project/app.js" ] []) ])
                    |> Tuple.first
                    |> Expect.equal "<!doctype html><div><script src=\"/project/app.js?v=abc\"></script></div>"
        ]


isErr : Result e a -> Expect.Expectation
isErr result =
    case result of
        Err _ ->
            Expect.pass

        Ok _ ->
            Expect.fail "expected a mistake"
