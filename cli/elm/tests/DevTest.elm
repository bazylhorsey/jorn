module DevTest exposing (suite)

import Cli.Dev as Dev
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "jorn dev's proxies"
        [ test "longest path first, without trailing slashes" <|
            \_ ->
                Dev.proxies [ ( "/api", "http://localhost:3000/api" ), ( "/api/v2/", "https://localhost:4000" ), ( "/", "http://[::1]:5000/" ) ]
                    |> Expect.equal
                        (Ok
                            [ { from = "/api/v2", to = "https://localhost:4000" }
                            , { from = "/api", to = "http://localhost:3000/api" }
                            , { from = "/", to = "http://[::1]:5000/" }
                            ]
                        )
        , test "a path starts with a slash" <|
            \_ ->
                Dev.proxies [ ( "api", "http://localhost:3000/api" ) ]
                    |> Expect.equal (Err "A proxy's path starts with a slash, like \"/api\". \"api\" doesn't.")
        , test "an address is http or https" <|
            \_ ->
                Dev.proxies [ ( "/api", "ftp://localhost/api" ) ]
                    |> Expect.equal (Err "The proxy for /api needs an http or https address. \"ftp://localhost/api\" isn't one.")
        , test "and is an address" <|
            \_ ->
                List.map (\to -> Dev.proxies [ ( "/api", to ) ] |> Result.toMaybe) [ "localhost:3000", "http://", "http://local host", "http://localhost:99999", "api" ]
                    |> Expect.equal [ Nothing, Nothing, Nothing, Nothing, Nothing ]
        ]
