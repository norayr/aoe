MODULE MappedSeed;
(* SPDX-License-Identifier: GPL-3.0-only *)

VAR value: SIGNED32;

PROCEDURE Get*(): SIGNED32;
BEGIN RETURN value END Get;

PROCEDURE Reset*;
BEGIN value := 0 END Reset;

BEGIN value := 40
END MappedSeed.
