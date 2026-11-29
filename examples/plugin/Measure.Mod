MODULE Measure;
(* SPDX-License-Identifier: GPL-3.0-only *)
VAR step: SIGNED32;

PROCEDURE Value*(x: SIGNED32): SIGNED32;
BEGIN RETURN x+step END Value;

BEGIN INC(step) END Measure.
