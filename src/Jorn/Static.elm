module Jorn.Static exposing
    ( Program, site
    , Page, page
    , Asset, copy, compile, file
    , view
    )

{-| Build an app as a static site: a folder of HTML pages, scripts and
other files that any static host serves as they are, like GitHub Pages.

A site is a small Elm program of its own, which `jorn build` compiles and runs.
It lists the pages, each a whole HTML document, and the files that go next
to them:

    port module Site exposing (main)

    import Jorn.Static as Static
    import Json.Encode exposing (Value)
    import Main
    import Route

    port toJorn : Value -> Cmd msg

    main : Static.Program
    main =
        Static.site toJorn
            { url = "https://example.com"
            , pages = List.map (Route.toPath >> appPage) Route.all ++ [ appPage "/404.html" ]
            , assets =
                [ Static.copy "public" "/"
                , Static.compile "src/Main.elm" "/main.js"
                ]
            }

    appPage : String -> Static.Page
    appPage path =
        Static.page path
            (\url -> shell (Static.view { init = Main.init, view = Main.view } () url))

Here every page is the app, from `Jorn.Navigation`, at one of its routes, so
the same app runs as a client app or builds as a static site. A page can
also be any view of your own.

`jorn build` writes each page to its path, as `about/index.html` for
`"/about"`, copies and compiles the assets, and writes Jorn's script for the
page to `/jorn.js`. A stylesheet that imports `tailwindcss` is built with the
Tailwind CLI on the way, with the classes the views use. Scripts and stylesheets that pages refer to from the site's root,
like `"/main.js"`, get a hash of their contents added to their URL, so a
returning visitor never gets new HTML with an old script. That happens in
`src` and `href` attributes and in quoted paths in inline scripts and
styles, on the view before it becomes HTML, and in quoted paths in the
scripts it compiles from TypeScript. Raw HTML is left as it is.

A page's HTML is what someone sees before the app's script has loaded, and
what search engines and link previews read. Each page's function gets the
page's URL, so its `<head>` can have its own description, canonical link and
Open Graph tags, and `file` can make a sitemap from the same list as the
pages. In the browser, `start` adopts the page's HTML as the app starts:
every node that fits the app's first view stays as it is and gets its
handlers, so nothing on screen is rebuilt, and anything the visitor typed
before the script loaded stays too.


# Sites

@docs Program, site


# Pages

@docs Page, page


# Other files

@docs Asset, copy, compile, file


# Apps

@docs view

-}

import Dict exposing (Dict)
import Jorn.Effect exposing (Effect)
import Jorn.Element exposing (Element)
import Jorn.Internal.Navigation as Internal
import Jorn.Internal.Static as Build exposing (Stamp)
import Jorn.Internal.Vdom as Vdom
import Jorn.Navigation as Navigation
import Json.Decode as Decode
import Json.Encode as Encode exposing (Value)
import Url exposing (Url)


{-| A site, ready to be the `main` that `jorn build` runs.
-}
type alias Program =
    Platform.Program Value () Never


{-| Describe a site. `url` is where its root will be served, like
`"https://example.com"`, so each page knows its own URL. For a site in a
folder of a domain, like a GitHub project page, give the folder too, as in
`"https://you.github.io/project"`, and put it in front of the paths your
pages refer to: `"/project/main.js"`.

The site goes to `jorn build` through a port called `toJorn`, which you
declare:

    port toJorn : Value -> Cmd msg

-}
site :
    (Value -> Cmd Never)
    ->
        { url : String
        , pages : List Page
        , assets : List Asset
        }
    -> Program
site toJorn config =
    Platform.worker
        { init = \flags -> ( (), toJorn (answer config flags) )
        , update = \_ model -> ( model, Cmd.none )
        , subscriptions = \_ -> Sub.none
        }


{-| `jorn build` runs the site twice. The first time it gets the site's
files, each path checked and turned into the names of the folders and file
it's written to. The second time it gets the hashes of the files it wrote,
and then the pages, with the hashes in their URLs.
-}
answer : { url : String, pages : List Page, assets : List Asset } -> Value -> Value
answer config flags =
    case checkSite config of
        Err text ->
            Encode.object [ ( "error", Encode.string text ) ]

        Ok checked ->
            case Decode.decodeValue (Decode.field "hashes" (Decode.dict Decode.string)) flags of
                Ok hashes ->
                    encodePages checked hashes

                Err _ ->
                    encodeSite checked


type alias Checked =
    { root : String
    , base : String
    , pages : List CheckedPage
    , assets : List Value
    }


type alias CheckedPage =
    { path : String
    , url : Url
    , file : List String
    , render : Url -> Stamp -> ( String, List String )
    }


checkSite : { url : String, pages : List Page, assets : List Asset } -> Result String Checked
checkSite config =
    let
        root =
            if String.endsWith "/" config.url then
                String.dropRight 1 config.url

            else
                config.url
    in
    case Url.fromString config.url of
        Just { path, query, fragment } ->
            if query /= Nothing || fragment /= Nothing then
                Err ("The site's url, " ++ config.url ++ ", should be where its root is, without a query or a fragment.")

            else
                Result.map2
                    (\pages assets ->
                        { root = root
                        , base =
                            if String.endsWith "/" path then
                                path

                            else
                                path ++ "/"
                        , pages = pages
                        , assets = assets
                        }
                    )
                    (Build.combine (List.map (checkPage root) config.pages))
                    (Build.combine (List.map checkAsset config.assets))

        Nothing ->
            Err ("The site's url, " ++ config.url ++ ", isn't a URL. It should look like \"https://example.com\".")


checkPage : String -> Page -> Result String CheckedPage
checkPage root (Page path render) =
    Build.sitePath ("the page " ++ path) path
        |> Result.andThen
            (\names ->
                case Url.fromString (root ++ path) of
                    Just url ->
                        Ok
                            { path = path
                            , url = url
                            , file =
                                if isHtmlFile names && not (String.endsWith "/" path) then
                                    names

                                else
                                    names ++ [ "index.html" ]
                            , render = render
                            }

                    Nothing ->
                        Err ("The page " ++ path ++ " needs a path from the site's root, like \"/about\".")
            )


isHtmlFile : List String -> Bool
isHtmlFile names =
    List.reverse names
        |> List.head
        |> Maybe.map (String.endsWith ".html")
        |> Maybe.withDefault False


checkAsset : Asset -> Result String Value
checkAsset asset =
    case asset of
        Copy from to ->
            Build.sitePath ("the copy of " ++ from) to
                |> Result.map
                    (\names ->
                        Encode.object
                            [ ( "copy", Encode.string from )
                            , ( "to", Encode.list Encode.string names )
                            , ( "folder", Encode.bool (String.endsWith "/" to) )
                            ]
                    )

        Compile from to ->
            Build.sitePath ("the compiled " ++ from) to
                |> Result.andThen
                    (\names ->
                        if List.reverse names |> List.head |> Maybe.map (String.endsWith ".js") |> Maybe.withDefault False then
                            Ok (Encode.object [ ( "compile", Encode.string from ), ( "to", Encode.list Encode.string names ) ])

                        else
                            Err (from ++ " compiles to JavaScript, so its path in the site should end in .js.")
                    )

        File to text ->
            Build.sitePath ("the file " ++ to) to
                |> Result.andThen
                    (\names ->
                        if List.isEmpty names || String.endsWith "/" to then
                            Err ("The file " ++ to ++ " needs a file name, like \"/robots.txt\".")

                        else
                            Ok
                                (Encode.object
                                    [ ( "text", Encode.string text )
                                    , ( "path", Encode.string to )
                                    , ( "to", Encode.list Encode.string names )
                                    ]
                                )
                    )


encodeSite : Checked -> Value
encodeSite checked =
    Encode.object
        [ ( "site"
          , Encode.object
                [ ( "url", Encode.string checked.root )
                , ( "base", Encode.string checked.base )
                , ( "pages"
                  , Encode.list
                        (\checkedPage ->
                            Encode.object
                                [ ( "path", Encode.string checkedPage.path )
                                , ( "to", Encode.list Encode.string checkedPage.file )
                                ]
                        )
                        checked.pages
                  )
                , ( "assets", Encode.list identity checked.assets )
                ]
          )
        ]


{-| Every page as HTML, with the hashes in its URLs, and a warning for each
script or stylesheet a page refers to that the site doesn't have.
-}
encodePages : Checked -> Dict String String -> Value
encodePages checked hashes =
    let
        stamp =
            Build.version checked.base hashes

        rendered =
            List.map (\checkedPage -> ( checkedPage, checkedPage.render checkedPage.url stamp )) checked.pages

        servedFrom =
            if checked.base == "/" then
                ""

            else
                ", which is served from " ++ checked.base

        warnings =
            List.concatMap
                (\( checkedPage, ( _, missing ) ) ->
                    List.map (\ref -> String.join "/" checkedPage.file ++ " refers to " ++ ref ++ ", which isn't in the site" ++ servedFrom ++ ".") missing
                )
                rendered
    in
    Encode.object
        [ ( "pages"
          , Encode.list
                (\( checkedPage, ( html, _ ) ) ->
                    Encode.object [ ( "to", Encode.list Encode.string checkedPage.file ), ( "html", Encode.string html ) ]
                )
                rendered
          )
        , ( "warnings", Encode.list Encode.string warnings )
        ]


{-| One HTML page of the site.
-}
type Page
    = Page String (Url -> Stamp -> ( String, List String ))


{-| A page at this path from the site's root, with the whole document that
goes there, from `<html>` down. The function gets the page's URL.

A path like `"/about"` is written to `about/index.html`, which static hosts
serve at `/about/`, and `"/"` to `index.html`. A path that ends in `.html`,
like `"/404.html"`, is written to that file.

Pages from a list of values are a `List.map` away:

    List.map (\post -> Static.page ("/posts/" ++ post.slug) (postPage post)) posts

-}
page : String -> (Url -> Element msg) -> Page
page path document =
    Page path (\url stamp -> Build.stampedDocument stamp (document url))


{-| A file the site serves that isn't a page.
-}
type Asset
    = Copy String String
    | Compile String String
    | File String String


{-| Copy a file, or everything in a folder, from the folder `jorn build`
runs in to this path in the site:

    Static.copy "public" "/"

    Static.copy "images/logo.svg" "/logo.svg"

-}
copy : String -> String -> Asset
copy =
    Copy


{-| Compile an Elm program with `elm make --optimize` to this path in the
site. This is how the app gets to the browser:

    Static.compile "src/Main.elm" "/main.js"

A `.ts` or `.mts` file is TypeScript: `jorn build` takes its types out, adds
hashes to the paths it quotes, as it does in a page's inline scripts, and
writes the module that's left. So a page can start its app from a script
of your own, with types:

    Static.compile "src/start.ts" "/start.js"

Only types come out, so it can't have an `enum` or a `namespace`, and
nothing is bundled: its imports are the browser's.

-}
compile : String -> String -> Asset
compile =
    Compile


{-| A file with this text, like a sitemap or a feed made from the same list
as the pages:

    Static.file "/robots.txt" "User-agent: *\nAllow: /\n"

-}
file : String -> String -> Asset
file =
    File


{-| What an app made with `Jorn.Navigation.application` shows at this URL:
its `view` of the model its `init` gives, with these flags. Put `body` in
the element the page starts the app in, as its only child, and `title` in
the page's `<title>`:

    shell : { title : String, body : Element msg } -> Element msg
    shell app =
        Html.html [ Attribute.lang "en" ]
            [ Html.head []
                [ Html.meta [ Attribute.charset "utf-8" ]
                , Html.title [] [ Element.text app.title ]
                , Html.link [ Attribute.rel "stylesheet", Attribute.href "/style.css" ]
                ]
            , Html.body []
                [ Html.div [ Attribute.id "app" ] [ app.body ]
                , Html.script [ Attribute.src "/main.js" ] []
                , Html.script [ Attribute.type_ "module" ]
                    [ Element.text "import { start } from \"/jorn.js\";\nstart(Elm.Main, document.getElementById(\"app\"));" ]
                ]
            ]

`body` is the view as `start` mounts it, so the page and the app agree on
every node, and `start` adopts the page's HTML instead of rebuilding it.
For that, the page has to start the app with the same flags as here, and it
starts at the same URL. Commands from `init` don't run: anything a page needs
at build time comes from the flags or from Elm code the site shares with the
app. If the app's first view in the browser differs anyway, say because it
reads the time, only the nodes that differ change.

Give it your app's `init` and `view`, not the record you give
`Navigation.application`, since the site has a port called `toJorn` of its
own and a program can't have two ports with the same name.

-}
view :
    { a
        | init : flags -> Url -> Navigation.Key -> ( model, Effect msg )
        , view : model -> Navigation.Document msg
    }
    -> flags
    -> Url
    -> { title : String, body : Element msg }
view app flags url =
    let
        ( model, _ ) =
            app.init flags url Internal.Key

        document =
            app.view model
    in
    { title = document.title
    , body = Vdom.root (Jorn.Element.fragment document.body)
    }
