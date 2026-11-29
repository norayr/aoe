MODULE Measure;
(* SPDX-License-Identifier: GPL-3.0-only *)
VAR previous: SIGNED32;

PROCEDURE Value*(x: SIGNED32): SIGNED32;
BEGIN previous := x; RETURN previous+1 END Value;

END Measure.
