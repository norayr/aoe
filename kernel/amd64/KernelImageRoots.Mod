MODULE KernelImageRoots;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, M := KernelMutexes;

TYPE Range* = RECORD first,limit: ADDRESS; next: RangePtr END;
	RangePtr = POINTER {UNSAFE, UNTRACED} TO Range;
	Visitor* = PROCEDURE(arg,first,limit: ADDRESS);

VAR head: RangePtr; lock: M.Mutex;

PROCEDURE Check(status: SIGNED64);
BEGIN IF status # 0 THEN HALT(106) END END Check;

(* Caller holds lock. Do not inspect node until it is in the list. *)
PROCEDURE Find(node: RangePtr; VAR previous: RangePtr): BOOLEAN;
VAR p: RangePtr;
BEGIN
	previous := NIL; p := head;
	WHILE (p # NIL) & (p # node) DO previous := p; p := p.next END;
	RETURN p # NIL
END Find;

(* Register a nonempty writable range using caller-owned storage. Neither
   the range nor its descriptor may move or disappear before Remove. *)
PROCEDURE Add*(VAR range: Range; first,limit: ADDRESS): BOOLEAN;
VAR node,previous: RangePtr; added: BOOLEAN;
BEGIN
	IF (first <= 0) OR (limit <= first) THEN RETURN FALSE END;
	node := SYSTEM.VAL(RangePtr,ADDRESS OF range);
	Check(M.Lock(lock)); added := ~Find(node,previous);
	IF added THEN range.first := first; range.limit := limit; range.next := head; head := node END;
	Check(M.Unlock(lock)); RETURN added
END Add;

PROCEDURE Remove*(VAR range: Range): BOOLEAN;
VAR node,previous: RangePtr; found: BOOLEAN;
BEGIN
	node := SYSTEM.VAL(RangePtr,ADDRESS OF range);
	Check(M.Lock(lock)); found := Find(node,previous);
	IF found THEN
		IF previous = NIL THEN head := range.next ELSE previous.next := range.next END;
		range.first := 0; range.limit := 0; range.next := NIL
	END;
	Check(M.Unlock(lock)); RETURN found
END Remove;

(* Pin before taking the heap and thread registry locks. Do not acquire
   the image lock after other threads have been parked. *)
PROCEDURE Pin*;
BEGIN Check(M.Lock(lock)) END Pin;

PROCEDURE Unpin*;
BEGIN Check(M.Unlock(lock)) END Unpin;

PROCEDURE VisitPinned*(visit: Visitor; arg: ADDRESS);
VAR p: RangePtr;
BEGIN
	IF visit = NIL THEN RETURN END;
	p := head;
	WHILE p # NIL DO visit(arg,p.first,p.limit); p := p.next END
END VisitPinned;

(* Prevent removal (and therefore unmapping) while visiting. Callbacks
   must not take locks or wait for a thread that might use this registry. *)
PROCEDURE Visit*(visit: Visitor; arg: ADDRESS);
BEGIN
	Pin; VisitPinned(visit,arg); Unpin
END Visit;

END KernelImageRoots.
