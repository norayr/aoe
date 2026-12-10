MODULE MappedPeer;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Commands, MappedSeed;

VAR bumps: SIGNED32;

PROCEDURE Bump*;
BEGIN MappedSeed.Bump; INC(bumps) END Bump;

PROCEDURE Show*(context: Commands.Context);
BEGIN context.out.Int(MappedSeed.Get(),0); context.out.Ln END Show;

PROCEDURE ReadInput*(context: Commands.Context);
VAR ch: CHAR;
BEGIN context.in.Char(ch); context.out.Char(ch) END ReadInput;

PROCEDURE Status*(CONST args: Args.List): SIGNED32;
BEGIN
	IF args.count = 0 THEN RETURN 256 END;
	RETURN -1
END Status;

END MappedPeer.
