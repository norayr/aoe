MODULE ActiveObjectContract;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Commands, Heaps;

CONST WorkerCount = 8; IncrementsPerWorker = 2000;

TYPE
	Payload = POINTER TO RECORD value: SIGNED32 END;

	Coordinator = OBJECT
	VAR ready, finished, total: SIGNED32; released: BOOLEAN;

		PROCEDURE ArriveAndWait;
		BEGIN {EXCLUSIVE}
			INC(ready);
			AWAIT(released);
		END ArriveAndWait;

		PROCEDURE WaitForWorkers;
		BEGIN {EXCLUSIVE}
			AWAIT(ready = WorkerCount);
		END WaitForWorkers;

		PROCEDURE Release;
		BEGIN {EXCLUSIVE}
			released := TRUE;
		END Release;

		PROCEDURE Increment;
		BEGIN {EXCLUSIVE}
			INC(total);
		END Increment;

		PROCEDURE Finish;
		BEGIN {EXCLUSIVE}
			INC(finished);
		END Finish;

		PROCEDURE WaitForCompletion(): SIGNED32;
		BEGIN {EXCLUSIVE}
			AWAIT(finished = WorkerCount);
			RETURN total;
		END WaitForCompletion;
	END Coordinator;

	Worker = OBJECT
	VAR coordinator: Coordinator; number: SIGNED32;

		PROCEDURE &Init(coordinator: Coordinator; number: SIGNED32);
		BEGIN SELF.coordinator := coordinator; SELF.number := number END Init;

		PROCEDURE Work;
		VAR payload: Payload; i: SIGNED32;
		BEGIN
			(* This reference remains live on the worker's stack across AWAIT. *)
			NEW(payload); payload.value := number;
			coordinator.ArriveAndWait;
			ASSERT(payload.value = number);
			FOR i := 1 TO IncrementsPerWorker DO coordinator.Increment END;
			coordinator.Finish;
		END Work;

		BEGIN {ACTIVE}
			Work;
	END Worker;

PROCEDURE Run*(context: Commands.Context);
VAR coordinator: Coordinator; workers: ARRAY WorkerCount OF Worker;
	garbage: Payload; i: SIGNED32;
BEGIN
	NEW(coordinator);
	FOR i := 0 TO WorkerCount-1 DO NEW(workers[i], coordinator, i) END;
	coordinator.WaitForWorkers;
	(* All worker stacks contain live references while they wait at the gate. *)
	Heaps.InvokeGC;
	FOR i := 1 TO 10000 DO NEW(garbage); garbage.value := i END;
	Heaps.InvokeGC;
	coordinator.Release;
	ASSERT(coordinator.WaitForCompletion() = WorkerCount * IncrementsPerWorker);
	context.out.String("active object contract passed"); context.out.Ln;
END Run;

END ActiveObjectContract.
