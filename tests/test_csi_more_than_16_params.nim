## test_csi_more_than_16_params.nim -- CSI sequences with more than
## CSI_ARGS_MAX (16) parameters must not overflow `parser.v.csi.args[]`.
##
## Regression test: the vendored libvterm parser kept advancing `argi` on
## every `;` and `:` in `CSI_ARGS` without checking `CSI_ARGS_MAX`, writing
## past `args[16]` into `vt->parser.callbacks` and crashing with SIGSEGV
## (exit 139). The parser must cap stored parameters at 16, ignore parameters
## beyond the 16th, never set `CSI_ARG_FLAG_MORE` on the last stored slot,
## and still dispatch the sequence so subsequent text renders normally.

import std/[strutils, unicode]
import nim_libvterm
import ./test_helpers

proc repeatParams(count: int; sep: string; prefix: openArray[string];
                  fill: string): string =
  var parts: seq[string] = @[]
  for p in prefix:
    parts.add p
  while parts.len < count:
    parts.add fill
  parts.join(sep)

block exact_17_param_reproducer:
  # Exact 17-parameter SGR sequence from the bug report on a fresh 2x10 screen.
  var s = newScreen(2, 10)
  s.feed("\x1b[4;38;2;255;255;255;48;2;60;60;60;1;1;1;1;1;1mhello")
  let row0 = rowAsString(s, 0)
  doAssert row0 == "hello", "expected 'hello', got '" & row0 & "'"
  let c0 = s.cellAt(0, 0)
  doAssert c0.rune == Rune(uint32('h'))
  doAssert c0.underline == usSingle
  doAssert caBold in c0.attrs
  doAssert c0.fg == Color(kind: ckRgb, r: 255, g: 255, b: 255)
  doAssert c0.bg == Color(kind: ckRgb, r: 60, g: 60, b: 60)
  echo "exact-17-param-reproducer OK"

block semicolon_17_20_64_params:
  # 17, 20, and 64 semicolon-separated parameters: first 16 are dispatched,
  # parameters beyond the 16th (here SGR 0 reset) are ignored, and text
  # renders afterwards.
  for count in [17, 20, 64]:
    var parts = @["1", "3"]
    while parts.len < 16:
      parts.add "1"
    while parts.len < count:
      parts.add "0"
    let seqStr = "\x1b[" & parts.join(";") & "mok"
    var s = newScreen(2, 10)
    s.feed(seqStr)
    let row0 = rowAsString(s, 0)
    doAssert row0 == "ok", "semicolon count=" & $count & " row0='" & row0 & "'"
    let c0 = s.cellAt(0, 0)
    doAssert caBold in c0.attrs, "semicolon count=" & $count & " lost bold"
    doAssert caItalic in c0.attrs, "semicolon count=" & $count & " lost italic"
  echo "semicolon-17-20-64-params OK"

block colon_17_20_64_params:
  # 17, 20, and 64 colon-separated sub-parameters. Colon sub-parameters
  # share the same CSI_ARGS_MAX array and must not leave CSI_ARG_FLAG_MORE
  # set on the 16th slot (index 15), which would cause pen.c to read past
  # args[15].
  for count in [17, 20, 64]:
    let seqStr = "\x1b[" & repeatParams(count, ":", ["4", "3"], "1") & "mhi"
    var s = newScreen(2, 10)
    s.feed(seqStr)
    let row0 = rowAsString(s, 0)
    doAssert row0 == "hi", "colon count=" & $count & " row0='" & row0 & "'"
    doAssert s.cellAt(0, 0).underline == usCurly,
      "colon count=" & $count & " expected curly underline"
  echo "colon-17-20-64-params OK"

block colon_boundary_at_slot_16:
  # Put SGR 4 (which checks CSI_ARG_HAS_MORE in pen.c) in the 16th slot
  # followed by `:3` as the 17th parameter. Because the 17th parameter is
  # dropped, the 16th slot must not carry CSI_ARG_FLAG_MORE.
  var parts: seq[string] = @[]
  for _ in 0 ..< 15:
    parts.add "1"
  let seqStr = "\x1b[" & parts.join(";") & ";4:3mxyz"
  var s = newScreen(2, 10)
  s.feed(seqStr)
  let row0 = rowAsString(s, 0)
  doAssert row0 == "xyz", "slot-16 colon boundary row0='" & row0 & "'"
  let c0 = s.cellAt(0, 0)
  doAssert caBold in c0.attrs
  doAssert c0.underline == usSingle
  echo "colon-boundary-at-slot-16 OK"

block mixed_semicolon_and_colon_params:
  # Mixed semicolon and colon sub-parameters totaling 17, 20, and 64 params.
  for count in [17, 20, 64]:
    var seqBody = "4:3;38:2::255:255:255;48:2::60:60:60" # 14 slots
    var used = 14
    while used < count:
      seqBody.add(if (used and 1) == 0: ";1" else: ":1")
      inc used
    var s = newScreen(2, 10)
    s.feed("\x1b[" & seqBody & "mtext")
    let row0 = rowAsString(s, 0)
    doAssert row0 == "text", "mixed count=" & $count & " row0='" & row0 & "'"
    doAssert s.cellAt(0, 0).underline == usCurly
  echo "mixed-semicolon-and-colon-params OK"
