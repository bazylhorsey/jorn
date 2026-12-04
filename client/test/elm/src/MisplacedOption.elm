module MisplacedOption exposing (view)

{-| This must not compile, and CI checks that it doesn't: the options in
`Jorn.Event` take an event handler and nothing else, so one put around
another attribute is a mistake the compiler catches.
-}

import Jorn.Attribute as Attribute
import Jorn.Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Event as Event


view : Element ()
view =
    Html.input [ Event.debounce 300 (Attribute.class "search") ]
