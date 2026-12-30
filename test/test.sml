structure Tests =
struct
  open Harness
  structure R = Riff
  fun run () =
  let
    val chunks = [ { id = "fmt ", data = "PCM" }, { id = "data", data = "abcd" } ]
    val () = section "round-trip"
    val enc = R.encode chunks
    val dec = R.decode enc
    val () = checkInt "chunk count" (2, List.length dec)
    val () = checkString "first id" ("fmt ", #id (List.nth (dec, 0)))
    val () = checkString "data payload" ("abcd", #data (List.nth (dec, 1)))
    val () = checkRaises "bad magic" (fn () => ignore (R.decode "NOPE"))

    val () = section "tree round-trip (nested LIST)"
    (* RIFF(WAVE) { fmt , LIST(INFO){ IART, INAM }, data } *)
    val tree =
      R.Container
        { tag = "RIFF", form = "WAVE"
        , children =
            [ R.Leaf { id = "fmt ", data = "PCM" }
            , R.Container
                { tag = "LIST", form = "INFO"
                , children =
                    [ R.Leaf { id = "IART", data = "artist" }
                    , R.Leaf { id = "INAM", data = "name" } ] }
            , R.Leaf { id = "data", data = "abcd" } ] }
    val encTree = R.encodeTree tree
    val parsed = R.parseTree encTree
    val () = checkBool "top form WAVE" (true, R.formOf parsed = SOME "WAVE")

    val () = section "find / findAll across nesting"
    val () = (case R.find "fmt " parsed of
                  SOME c => checkString "find fmt data" ("PCM", #data c)
                | NONE => checkBool "find fmt" (true, false))
    val () = (case R.find "IART" parsed of
                  SOME c => checkString "find nested IART" ("artist", #data c)
                | NONE => checkBool "find IART" (true, false))
    val () = checkBool "find missing -> NONE" (true, R.find "zzzz" parsed = NONE)
    val () = checkInt "findAll leaves total via data" (4,
               List.length (R.findAll "fmt " parsed
                          @ R.findAll "IART" parsed
                          @ R.findAll "INAM" parsed
                          @ R.findAll "data" parsed))

    val () = section "nested container structure preserved"
    val () = (case parsed of
                  R.Container { children, ... } =>
                    (checkInt "top has 3 children" (3, List.length children);
                     case List.nth (children, 1) of
                         R.Container { form, children = gk, ... } =>
                           (checkBool "inner is INFO" (true, form = "INFO");
                            checkInt "inner has 2 leaves" (2, List.length gk))
                       | R.Leaf _ => checkBool "inner is container" (true, false))
                | R.Leaf _ => checkBool "top is container" (true, false))

    val () = section "strict validation"
    val () = checkRaises "parseTree bad magic" (fn () => ignore (R.parseTree "NOPExxxx"))
    val () = checkRaises "parseTree too short" (fn () => ignore (R.parseTree "RIF"))
    (* declared size overruns the buffer *)
    val overrun = "RIFF" ^ "\255\255\255\127" ^ "WAVE"
    val () = checkRaises "parseTree overrun" (fn () => ignore (R.parseTree overrun))

    (* checkRaises accepts any exception; these must be Format itself *)
    fun checkFormat name thunk =
      checkBool name (true, (ignore (thunk ()); false)
                            handle R.Format _ => true | _ => false)

    val () = section "decode raises Format on bad sizes"
    val () = checkString "encoded size" ("36", Int.toString (String.size enc))
    val () = checkFormat "decode, last byte dropped"
               (fn () => R.decode (String.substring (enc, 0, String.size enc - 1)))
    val () = checkFormat "decode, RIFF size past end"
               (fn () => R.decode "RIFF\100\000\000\000WAVE")
    val () = checkFormat "decode, RIFF size one past end"
               (fn () => R.decode "RIFF\005\000\000\000WAVE")
    val () = checkInt "decode, RIFF size exact"
               (0, List.length (R.decode "RIFF\004\000\000\000WAVE"))
    fun oneChunk (riffSize, sz, data) =
      R.decode ("RIFF" ^ str (chr riffSize) ^ "\000\000\000WAVEdata"
                ^ str (chr sz) ^ "\000\000\000" ^ data)
    val odd = [ { id = "data", data = "a" } ]
    val () = checkBool "decode, missing pad byte not counted in the RIFF size"
               (true, oneChunk (13, 1, "a") = odd)
    val () = checkBool "decode, missing pad byte counted in the RIFF size"
               (true, (oneChunk (14, 1, "a") = odd) handle _ => false)
    val () = checkFormat "decode, RIFF size one past the missing pad byte"
               (fn () => oneChunk (15, 1, "a"))
    val () = checkFormat "decode, RIFF size one past an even last chunk"
               (fn () => oneChunk (15, 2, "ab"))
    val () = checkFormat "decode, RIFF size 0xFFFFFFFF"
               (fn () => R.decode ("RIFF\255\255\255\255" ^ String.extract (enc, 8, NONE)))
    val () = checkFormat "decode, chunk size past RIFF end"
               (fn () => R.decode "RIFF\012\000\000\000WAVEdata\001\000\000\000")
    val () = checkFormat "decode, chunk size 0xFFFFFFFF"
               (fn () => R.decode "RIFF\012\000\000\000WAVEdata\255\255\255\255")
    val () = checkFormat "decode, truncated chunk header"
               (fn () => R.decode "RIFF\008\000\000\000WAVEfmt ")

    val () = section "parseTree raises Format on bad sizes"
    val () = checkFormat "size 0x7FFFFFFF" (fn () => R.parseTree overrun)
    val () = checkFormat "size 0x80000000"
               (fn () => R.parseTree "RIFF\000\000\000\128WAVE")
    val () = checkFormat "child size 0xFFFFFFFF"
               (fn () => R.parseTree "RIFF\012\000\000\000WAVEdata\255\255\255\255")
    val () = checkFormat "4 stray bytes in container"
               (fn () => R.parseTree "RIFF\008\000\000\000WAVEfmt ")
    val () = checkFormat "7 stray bytes in container"
               (fn () => R.parseTree "RIFF\011\000\000\000WAVEfmt \000\000\000")
    val () = checkBool "empty child chunk is complete"
               (true, R.parseTree "RIFF\012\000\000\000WAVEfmt \000\000\000\000"
                      = R.Container { tag = "RIFF", form = "WAVE"
                                    , children = [ R.Leaf { id = "fmt ", data = "" } ] })
    val () = checkInt "missing final pad byte is accepted"
               (1, List.length (R.findAll "data"
                     (R.parseTree "RIFF\013\000\000\000WAVEdata\001\000\000\000a")))

    val () = section "writers reject ids that cannot be read back"
    fun riff children = R.Container { tag = "RIFF", form = "WAVE", children = children }
    val () = checkFormat "encode, 3-byte id"
               (fn () => R.encode [ { id = "fmt", data = "abcd" } ])
    val () = checkFormat "encode, 5-byte id"
               (fn () => R.encode [ { id = "fmt  ", data = "abcd" } ])
    val () = checkFormat "encodeTree, 3-byte leaf id"
               (fn () => R.encodeTree (riff [ R.Leaf { id = "fmt", data = "" } ]))
    val () = checkFormat "encodeTree, leaf id LIST"
               (fn () => R.encodeTree (riff [ R.Leaf { id = "LIST", data = "ab" } ]))
    val () = checkFormat "encodeTree, leaf id RIFF"
               (fn () => R.encodeTree (riff [ R.Leaf { id = "RIFF", data = "abcd" } ]))
    val () = checkFormat "encodeTree, 3-byte form"
               (fn () => R.encodeTree (R.Container { tag = "RIFF", form = "WAV", children = [] }))
    val () = checkFormat "encodeTree, container tag JUNK"
               (fn () => R.encodeTree (R.Container { tag = "JUNK", form = "WAVE", children = [] }))
    (* the flat API reads a LIST as one raw chunk, so it must write one too *)
    val list = [ { id = "LIST", data = "INFO" } ]
    val () = checkBool "flat LIST chunk round-trips" (true, R.decode (R.encode list) = list)
  in Harness.run () end
end
