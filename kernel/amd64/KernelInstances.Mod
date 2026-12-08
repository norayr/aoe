MODULE KernelInstances;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Heaps, M := KernelMonitors, T := KernelThreads;

(* Bootstrap allocation for simple-metadata OBJECTs. Each zeroed block
   contains a private monitor and the descriptor word immediately before
   the aligned receiver. The descriptor starts with the payload size. *)
TYPE Header = RECORD monitor: M.Monitor; thread: T.Thread END;
	HeaderPtr = POINTER {UNSAFE, UNTRACED} TO Header;
CONST Prefix = ((SIZEOF(Header) + SIZEOF(ADDRESS) + 15) DIV 16) * 16;
	StackBytes = 128 * 1024;

PROCEDURE Of(self: ADDRESS): HeaderPtr;
BEGIN RETURN SYSTEM.VAL(HeaderPtr,self-Prefix) END Of;

PROCEDURE NewObject*(VAR obj: ADDRESS; tag: ADDRESS);
VAR bytes: SIGNED64; storage: ANY;
BEGIN
	obj := 0; SYSTEM.GET(tag, bytes);
	IF (bytes < 0) OR (bytes > MAX(SIGNED64)-Prefix-1) THEN RETURN END;
	IF bytes = 0 THEN bytes := 1 END;
	Heaps.NewSys(storage,Prefix + bytes,FALSE);
	IF storage = NIL THEN RETURN END;
	obj := SYSTEM.VAL(ADDRESS,storage) + Prefix;
	SYSTEM.PUT(obj - SIZEOF(ADDRESS), tag)
END NewObject;

PROCEDURE Enter*(self: ADDRESS);
BEGIN M.Enter(Of(self).monitor) END Enter;

PROCEDURE Leave*(self: ADDRESS);
BEGIN M.Leave(Of(self).monitor) END Leave;

PROCEDURE WaitUntil*(self: ADDRESS; predicate: M.Predicate; frame: ADDRESS);
BEGIN M.WaitUntil(Of(self).monitor, predicate, frame) END WaitUntil;

(* Called once by NEW, after initialization. The body takes self as its
   sole argument, just as for a direct call using the Oberon convention. *)
PROCEDURE Start*(body: T.Body; self: ADDRESS): SIGNED64;
BEGIN RETURN T.Start(Of(self).thread, StackBytes, body, self) END Start;

PROCEDURE Activate*(body: T.Body; self: ADDRESS);
BEGIN
	IF Start(body,self) # 0 THEN HALT(102) END
END Activate;

(* Single owner, after NEW returns, outside any monitor needed by the body. *)
PROCEDURE JoinAddress*(self: ADDRESS): SIGNED64;
BEGIN
	IF self = 0 THEN RETURN -22 END;
	RETURN T.Join(Of(self).thread)
END JoinAddress;

PROCEDURE Join*(obj: OBJECT): SIGNED64;
BEGIN RETURN JoinAddress(SYSTEM.VAL(ADDRESS,obj)) END Join;

END KernelInstances.
