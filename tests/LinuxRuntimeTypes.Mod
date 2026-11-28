MODULE LinuxRuntimeTypes;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Commands, Unix;

PROCEDURE Run*(context: Commands.Context);
BEGIN
	(* The current test target is Linux amd64. These layouts must not change
	   when the compiler's legacy numeric defaults are migrated. *)
	ASSERT(SIZEOF(Unix.mode_t) = 4);
	ASSERT(SIZEOF(Unix.ino_t) = 8);
	ASSERT(SIZEOF(Unix.off_t) = 8);
	ASSERT(SIZEOF(Unix.Timeval) = 16);
	ASSERT(SIZEOF(Unix.Timespec) = 16);
	ASSERT(SIZEOF(Unix.Status) = 144);
	context.out.String("Linux runtime type layouts passed"); context.out.Ln;
END Run;

END LinuxRuntimeTypes.
