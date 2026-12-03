module SiteTest exposing (suite)

{-| What each page of the site holds before the app starts: the app's view
at the page's address, and what search engines and link previews read.
client/test/site.mjs checks the folder `jorn build` writes, and what the app
does with these pages in a browser.
-}

import Expect exposing (Expectation)
import Jorn.Dev.Query as Query exposing (Selector)
import Jorn.Element exposing (Element)
import Json.Decode as Decode
import Main
import Posts exposing (Post)
import Route exposing (Route)
import Site
import Test exposing (Test, describe, test)
import Url exposing (Url)


suite : Test
suite =
    describe "The site example"
        [ describe "The front page" (indexed Route.Home "Notes" "Posts" (Just "Posts") "website" home)
        , describe "About" (indexed Route.About "About · Notes" "About" (Just "About") "website" about)
        , describe "A post"
            (List.concatMap
                (\post ->
                    indexed (Route.Post post.slug) (post.title ++ " · Notes") post.title Nothing "article" post.summary
                        ++ [ test (post.slug ++ " says it's a post in JSON-LD") <|
                                \_ ->
                                    page (Just (Route.Post post.slug))
                                        |> linkedData
                                        |> Expect.equal (Ok (blogPosting post))
                           ]
                )
                Posts.all
            )
        , describe "The page for addresses without one"
            [ test "says Not found" <|
                \_ ->
                    page Nothing
                        |> Expect.all
                            [ shows (Query.and (Query.tag "title") (Query.text "Not found · Notes"))
                            , shows (Query.and (Query.tag "h1") (Query.text "Not found"))
                            ]
            , test "asks search engines not to list it" <|
                \_ -> page Nothing |> shows (meta "name" "robots" "noindex")
            , test "has no canonical address, description or JSON-LD" <|
                \_ ->
                    page Nothing
                        |> Expect.all
                            [ lacks (Query.and (Query.tag "link") (Query.attribute "rel" "canonical"))
                            , lacks (Query.and (Query.tag "meta") (Query.attribute "name" "description"))
                            , lacks (Query.attribute "type" "application/ld+json")
                            ]
            , test "marks no link as the current page" <|
                \_ -> page Nothing |> lacks (Query.aria "current" "page")
            ]
        ]


{-| The checks for a page search engines list: the app's view at its
address, a description, the page's one address, and the Open Graph tags
link previews are made from.
-}
indexed : Route -> String -> String -> Maybe String -> String -> String -> List Test
indexed route title heading current kind description =
    let
        path =
            Route.toPath route

        address =
            "https://example.com" ++ path
    in
    [ test (path ++ " shows the app's view at its address") <|
        \_ ->
            page (Just route)
                |> Expect.all
                    [ shows (Query.and (Query.tag "title") (Query.text title))
                    , shows (Query.and (Query.tag "h1") (Query.text heading))
                    , case current of
                        Just label ->
                            shows (Query.and (Query.aria "current" "page") (Query.text label))

                        Nothing ->
                            lacks (Query.aria "current" "page")
                    ]
    , test (path ++ " has its description, address and Open Graph tags") <|
        \_ ->
            page (Just route)
                |> Expect.all
                    [ shows (meta "name" "description" description)
                    , shows (Query.and (Query.tag "link") (Query.and (Query.attribute "rel" "canonical") (Query.attribute "href" address)))
                    , shows (meta "property" "og:url" address)
                    , shows (meta "property" "og:title" title)
                    , shows (meta "property" "og:description" description)
                    , shows (meta "property" "og:type" kind)
                    , lacks (meta "name" "robots" "noindex")
                    ]
    ]


home : String
home =
    "Notes on one app that runs in the browser and builds as a static site, with Jorn."


about : String
about =
    "About this site, the example of a static site in Jorn's repository."


page : Maybe Route -> Element Main.Msg
page route =
    let
        path =
            Maybe.withDefault "/404.html" (Maybe.map Route.toPath route)
    in
    case Url.fromString ("https://example.com" ++ path) of
        Just pageUrl ->
            Site.document route pageUrl

        Nothing ->
            Jorn.Element.text ("Not an address: " ++ path)


meta : String -> String -> String -> Selector
meta key name content =
    Query.and (Query.tag "meta") (Query.and (Query.attribute key name) (Query.attribute "content" content))


shows : Selector -> Element msg -> Expectation
shows selector element =
    Query.has selector element
        |> Expect.equal True
        |> Expect.onFail ("Nothing on the page matches " ++ Query.toReadableString (Query.element selector))


lacks : Selector -> Element msg -> Expectation
lacks selector element =
    Query.has selector element
        |> Expect.equal False
        |> Expect.onFail ("Something on the page matches " ++ Query.toReadableString (Query.element selector))


type alias LinkedData =
    { kind : String, headline : String, description : String, published : String, url : String }


blogPosting : Post -> LinkedData
blogPosting post =
    { kind = "BlogPosting"
    , headline = post.title
    , description = post.summary
    , published = post.date
    , url = "https://example.com" ++ Route.toPath (Route.Post post.slug)
    }


linkedData : Element msg -> Result String LinkedData
linkedData element =
    case Query.find (Query.element (Query.attribute "type" "application/ld+json")) element of
        Just script ->
            Decode.decodeString
                (Decode.map5 LinkedData
                    (Decode.field "@type" Decode.string)
                    (Decode.field "headline" Decode.string)
                    (Decode.field "description" Decode.string)
                    (Decode.field "datePublished" Decode.string)
                    (Decode.field "url" Decode.string)
                )
                (textOf script)
                |> Result.mapError Decode.errorToString

        Nothing ->
            Err "No JSON-LD on the page"


{-| The text in an element, from its HTML.
-}
textOf : Element msg -> String
textOf element =
    Jorn.Element.toString element
        |> String.split "<"
        |> List.map (String.split ">" >> List.drop 1 >> String.concat)
        |> String.concat
