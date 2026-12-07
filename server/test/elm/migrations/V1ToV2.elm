module V1ToV2 exposing (migrate)

{-| Turns a model saved by version 1 of ChangedTypes.Model into version 2.

jorn codecs --new-version started it from the two versions in migrations/,
with a Debug.todo for each new field, changed type and constructor that's
gone. elm make --optimize refuses Debug.todo, and jorn codecs --check fails
while one is left.

-}

import V1.ChangedTypes
import V2.ChangedTypes


migrate : V1.ChangedTypes.Model -> V2.ChangedTypes.Model
migrate old =
    { count = String.fromInt old.count ++ " (migrated)"
    , inits = old.inits
    }
