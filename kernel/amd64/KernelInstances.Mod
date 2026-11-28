MODULE KernelInstances;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, M := KernelMonitors, Sys := LinuxAMD64Syscalls;

(* Bootstrap allocation for simple-metadata OBJECTs. Each zeroed mapping
   contains a private monitor and the descriptor word immediately before
   the aligned receiver. The descriptor starts with the payload size. *)
CONST Prefix = ((SIZEOF(M.Monitor) + SIZEOF(ADDRESS) + 15) DIV 16) * 16;
TYPE MonitorPtr = POINTER {UNSAFE, UNTRACED} TO M.Monitor;

PROCEDURE NewObject*(VAR obj: ADDRESS; tag: ADDRESS);
VAR bytes, base: SIGNED64;
BEGIN
	obj := 0; SYSTEM.GET(tag, bytes);
	IF (bytes < 0) OR (bytes > MAX(SIGNED64)-Prefix-1) THEN RETURN END;
	IF bytes = 0 THEN bytes := 1 END;
	base := Sys.Call6(9, 0, Prefix + bytes, 3, 22H, -1, 0);
	IF base < 0 THEN RETURN END;
	obj := base + Prefix; SYSTEM.PUT(obj - SIZEOF(ADDRESS), tag)
END NewObject;

PROCEDURE Enter*(self: ADDRESS);
BEGIN M.Enter(SYSTEM.VAL(MonitorPtr,self-Prefix)^) END Enter;

PROCEDURE Leave*(self: ADDRESS);
BEGIN M.Leave(SYSTEM.VAL(MonitorPtr,self-Prefix)^) END Leave;

PROCEDURE WaitUntil*(self: ADDRESS; predicate: M.Predicate; frame: ADDRESS);
BEGIN M.WaitUntil(SYSTEM.VAL(MonitorPtr,self-Prefix)^, predicate, frame) END WaitUntil;

END KernelInstances.
