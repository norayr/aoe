MODULE KernelStacks;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Sys := LinuxAMD64Syscalls;

CONST PageSize* = 4096;
	Mmap = 9; Mprotect = 10; Munmap = 11;
	PrivateAnonymous = 22H; ReadWrite = 3;
	Busy = -16; Invalid = -22;

TYPE Stack* = RECORD
	(* Half-open usable range. A page below bottom remains inaccessible. *)
	bottom-, top-: ADDRESS;
END;

(* A zeroed descriptor has no mapping. Give each mapping one owner; do not
   copy a live descriptor. Returns zero or a negative Linux error number. *)
PROCEDURE Allocate*(VAR stack: Stack; bytes: SIGNED64): SIGNED64;
VAR usable, base, result: SIGNED64;
BEGIN
	IF stack.top # 0 THEN RETURN Busy END;
	IF (bytes <= 0) OR (bytes > MAX(SIGNED64) - (2*PageSize-1)) THEN RETURN Invalid END;
	usable := ((bytes + PageSize-1) DIV PageSize) * PageSize;
	base := Sys.Call6(Mmap, 0, PageSize + usable, 0, PrivateAnonymous, -1, 0);
	IF base < 0 THEN RETURN base END;
	result := Sys.Call3(Mprotect, base + PageSize, usable, ReadWrite);
	IF result # 0 THEN
		RETURN RollBack(base, PageSize + usable, result)
	END;
	stack.bottom := base + PageSize; stack.top := stack.bottom + usable;
	RETURN 0
END Allocate;

PROCEDURE RollBack(base, bytes, cause: SIGNED64): SIGNED64;
VAR result: SIGNED64;
BEGIN
	result := Sys.Call3(Munmap, base, bytes, 0);
	IF result # 0 THEN RETURN result END;
	RETURN cause
END RollBack;

(* Only the owner may release, after the thread is no longer on this stack. *)
PROCEDURE Release*(VAR stack: Stack): SIGNED64;
VAR base, result: SIGNED64;
BEGIN
	IF stack.top = 0 THEN RETURN 0 END;
	base := stack.bottom - PageSize;
	result := Sys.Call3(Munmap, base, stack.top - base, 0);
	IF result = 0 THEN stack.bottom := 0; stack.top := 0 END;
	RETURN result
END Release;

END KernelStacks.
