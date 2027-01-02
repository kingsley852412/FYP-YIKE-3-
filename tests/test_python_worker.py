"""Exercise the real worker process and wire protocol, with a small fake game."""

from contextlib import contextmanager
import json
from pathlib import Path
import select
import socket
import subprocess
import sys
import unittest

WORKER = Path(__file__).resolve().parents[1] / "runtime" / "python_worker.py"
ARRAY_DATA = {"array": [3, 1, 2], "_goto_coordinates": [[0, 0], [1, 0], [2, 0]]}
SORT_DATA = {**ARRAY_DATA, "_manual_sort": True}


@contextmanager
def session(source, **limits):
    with socket.socket() as server:
        server.bind(("127.0.0.1", 0))
        server.listen(1)
        server.settimeout(5)
        process = subprocess.Popen(
            [sys.executable, "-I", "-u", str(WORKER), str(server.getsockname()[1]), "test-token"],
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
            creationflags=subprocess.CREATE_NO_WINDOW if sys.platform == "win32" else 0,
        )
        try:
            connection, _ = server.accept()
            with connection, connection.makefile("rb") as reader:
                connection.settimeout(5)

                def receive():
                    line = reader.readline()
                    if not line:
                        raise AssertionError("Worker disconnected unexpectedly")
                    return json.loads(line)

                def send(message):
                    connection.sendall((json.dumps(message) + "\n").encode())

                assert receive() == {"type": "hello", "token": "test-token"}
                send({"type": "run", "source": source, **limits})
                yield receive, send, connection
        finally:
            if process.poll() is None:
                process.kill()
            _, stderr = process.communicate(timeout=5)
            if stderr:
                raise AssertionError(stderr.decode())


def run_program(source, **limits):
    events = []
    position = [0, 0]
    directions = {"right": (1, 0), "left": (-1, 0), "up": (0, -1), "down": (0, 1)}
    with session(source, **limits) as (receive, send, _):
        while True:
            event = receive()
            events.append(event)
            if event["type"] == "call":
                method = event["method"]
                if method.startswith("robot.move_"):
                    dx, dy = directions[method.removeprefix("robot.move_")]
                    position[0] += dx * event["args"][0]
                    position[1] += dy * event["args"][0]
                    value = True
                elif method == "robot.position":
                    value = position
                elif method == "robot.can_move":
                    value = position[0] < 3
                elif method in ("array.__getitem__", "_wait", "array.swap"):
                    value = None
                elif method == "robot.submit":
                    value = event["args"] == [[1, 2, 3]]
                else:
                    raise AssertionError(method)
                send({"type": "result", "id": event["id"], "value": value})
            elif event["type"] in ("done", "error"):
                send({"type": "close"})
                return events


class WorkerTests(unittest.TestCase):
    def test_python_basics_and_live_state(self):
        events = run_program("""
def advance():
    while robot.can_move_right():
        robot.move_right()
advance()
values = [i * i for i in range(4)]
assert sum(values) == 14
assert type(values) == list
assert {'x': robot.position[0]} == {'x': 3}
assert robot.position == (3, 0)
print('到达', robot.position)
""")
        self.assertEqual(events[-1]["type"], "done")
        self.assertEqual([e["text"] for e in events if e["type"] == "output"], ["到达 (3, 0)\n"])

    def test_functions_classes_and_exceptions(self):
        events = run_program("""
class Counter:
    def __init__(self, value):
        self.value = value
    def add(self):
        self.value += 1
c = Counter(2)
c.add()
try:
    1 / 0
except ZeroDivisionError:
    print(c.value)
""")
        self.assertEqual(events[-1]["type"], "done")
        self.assertEqual(events[0]["text"], "3\n")

    def test_imports_rejected_before_any_action(self):
        for source in ("robot.move_right()\nimport math", "from math import sqrt",
                       "if False:\n    import os"):
            with self.subTest(source=source):
                events = run_program(source)
                self.assertEqual(len(events), 1)
                self.assertEqual(events[0]["name"], "SyntaxError")
                self.assertGreater(events[0]["line"], 0)

    def test_runtime_and_syntax_error_lines(self):
        for source, name, line in (("x = 1\n1 / 0", "ZeroDivisionError", 2),
                                   ("for x in range(3)\n    pass", "SyntaxError", 1),
                                   ("def f():\n    missing\nf()", "NameError", 2)):
            with self.subTest(name=name):
                error = run_program(source)[-1]
                self.assertEqual((error["name"], error["line"]), (name, line))

    def test_unavailable_capabilities(self):
        for source in ("open('example.txt')", "eval('1+1')", "exec('pass')",
                       "__import__('math')", "robot._channel"):
            with self.subTest(source=source):
                self.assertEqual(run_program(source)[-1]["type"], "error")

    def test_sorted_reports_player_line_and_manual_alternative(self):
        for call in ("sorted(array)", "alias(array, reverse=True)", "sorted([2, 1])"):
            with self.subTest(call=call):
                events = run_program("alias = sorted\n" + call, init_data=SORT_DATA)
                self.assertEqual(len(events), 1)
                error = events[0]
                self.assertEqual((error["type"], error["name"], error["line"]),
                                 ("error", "RuntimeError", 2))
                self.assertIn("sorted() is disabled", error["message"])
                self.assertIn("array.swap(i, j)", error["message"])

    def test_sorted_is_catchable_and_manual_swaps_still_work(self):
        events = run_program("""
try:
    sorted(array)
except RuntimeError:
    for end in range(len(array) - 1, 0, -1):
        for i in range(end):
            if array[i] > array[i + 1]:
                array.swap(i, i + 1)
assert robot.submit(array)
""", init_data=SORT_DATA)
        self.assertEqual(events[-1]["type"], "done")
        swaps = [e["args"] for e in events if e.get("method") == "array.swap"]
        self.assertEqual(swaps, [[0, 1], [1, 2]])
        reads = [e["args"] for e in events if e.get("method") == "array.__getitem__"]
        self.assertEqual(reads, [[0], [1], [1], [2], [0], [1]])

    def test_manual_sort_blocks_builtin_methods_and_copies(self):
        for code in ("array.sort()", "list.sort(array)", "list(array).sort()",
                     "f = [].sort\nf()", "f = list.sort\nf([2, 1])",
                     "match [2, 1]:\n    case list(sort=f): f()"):
            with self.subTest(code=code):
                events = run_program(code, init_data=SORT_DATA)
                self.assertEqual(len(events), 1)
                self.assertEqual(events[0]["name"], "SyntaxError")
                self.assertIn(".sort() is disabled", events[0]["message"])
        for code in ("robot.submit([1, 2, 3])", "robot.submit(list(array))",
                     "array = [1, 2, 3]\nrobot.submit(array)"):
            with self.subTest(code=code):
                events = run_program(code, init_data=SORT_DATA)
                self.assertIn("original array", events[-1]["message"])
                self.assertFalse(any(e.get("method") == "robot.submit" for e in events))

    def test_manual_sort_array_rejects_untracked_changes(self):
        for code in ("array[0] = 42", "array.append(1)", "array.reverse()", "list.reverse(array)",
                     "array[:]", "array.swap(0, 3)", "array.swap(-4, 0)", "array.swap(0, True)",
                     "match array:\n    case object(_items=items): items.reverse()"):
            with self.subTest(code=code):
                events = run_program(code, init_data=SORT_DATA)
                self.assertEqual(len(events), 1)
                self.assertEqual(events[0]["type"], "error")

    def test_manual_sort_counts_iteration_and_accepts_aliases(self):
        events = run_program("""
def arrange(a):
    assert [x for x in a] == [3, 1, 2]
    a.swap(0, 1)
    a.swap(1, -1)
    return a
assert robot.submit(arrange(array))
""", init_data=SORT_DATA)
        self.assertEqual(events[-1]["type"], "done")
        reads = [e["args"] for e in events if e.get("method") == "array.__getitem__"]
        self.assertEqual(reads, [[0], [1], [2]])

    def test_printing_a_sorting_array_counts_reads(self):
        events = run_program("print(array)", init_data=SORT_DATA)
        self.assertEqual(events[-1]["type"], "done")
        self.assertEqual(events[-2]["text"], "[3, 1, 2]\n")
        reads = [e["args"] for e in events if e.get("method") == "array.__getitem__"]
        self.assertEqual(reads, [[0], [1], [2]])

    def test_search_array_counts_reads_even_for_builtins(self):
        for op in ("list(array)", "tuple(array)", "[x for x in array]", "print(array)", "array.index(2)"):
            with self.subTest(op=op):
                events = run_program(op, init_data=ARRAY_DATA)
                self.assertEqual(events[-1]["type"], "done")
                reads = [e["args"] for e in events if e.get("method") == "array.__getitem__"]
                self.assertEqual(reads, [[0], [1], [2]])
        events = run_program("assert array.index(1, -2) == 1", init_data=ARRAY_DATA)
        self.assertEqual(events[-1]["type"], "done")
        self.assertEqual([e["args"] for e in events if e.get("method") == "array.__getitem__"], [[1]])

    def test_sorting_builtins_work_outside_manual_sorting_levels(self):
        events = run_program("""
values = [2, 1]
values.sort()
assert values == [1, 2]
assert sorted(values, reverse=True) == [2, 1]
""")
        self.assertEqual(events[-1]["type"], "done")
        events = run_program("assert sorted(array) == [1, 2, 3]", init_data=ARRAY_DATA)
        self.assertEqual(events[-1]["type"], "done")

    def test_invalid_api_arguments_and_names(self):
        for expression in ("robot.move_right(-1)", "robot.move_right(True)",
                           "robot.move_right(1.5)", "robot.move_right(101)",
                           "robot.can_move('diagonal')", "robot.teleport()",
                           "robot.sneak(-1, 3)", "robot.sneak(0, 0)",
                           "robot.sneak(29, 2)", "robot.sneak(True, 1)",
                           "robot.sneak(1.0, 1)", "robot.sneak(1)"):
            with self.subTest(expression=expression):
                events = run_program(expression)
                self.assertEqual(len(events), 1)
                self.assertEqual(events[0]["type"], "error")

    def test_infinite_loops_and_output_are_bounded(self):
        for source in ("while True: pass", "while True:\n    pass"):
            error = run_program(source, max_steps=1000)[-1]
            self.assertEqual(error["name"], "ProgramLimit")
        error = run_program("print('x' * 101)", max_output=100)[-1]
        self.assertEqual(error["name"], "ProgramLimit")

    def test_goto_uses_counted_move_calls(self):
        events = run_program("assert robot.goto([2, 1])\nprint(robot.position)")
        self.assertEqual(events[-1]["type"], "done")
        methods = [event["method"] for event in events if event["type"] == "call"]
        self.assertNotIn("robot.goto", methods)
        self.assertEqual(methods, [
            "robot.position", "robot.move_right", "robot.position",
            "robot.move_right", "robot.position", "robot.move_down",
            "robot.position", "robot.position",
        ])
        self.assertEqual([event["text"] for event in events if event["type"] == "output"],
                         ["(2, 1)\n"])

    def test_custom_list_sort_is_blocked(self):
        init_data = {
            "array": [3, 1, 2],
            "_goto_coordinates": [[0, 0], [0, 1], [0, 2]],
        }
        for source in ("array.sort()", "array.sort(reverse=True)"):
            with self.subTest(source=source):
                events = run_program(source, init_data=init_data)
                error = events[-1]
                self.assertEqual(error["type"], "error")
                self.assertEqual(error["name"], "RuntimeError")
                self.assertEqual(error["line"], 1)
                self.assertIn("Use array.swap(i, j)", error["message"])

    def test_custom_min_heap_operations(self):
        init_data = {"power_cells": [5, 1, 3, 1]}
        events = run_program("""
assert len(power_heap) == 4
assert power_heap.pop() == 1
assert power_heap.pop() == 1
power_heap.push(2)
power_heap.push(4)
assert len(power_heap) == 4
assert power_heap.pop() == 2
assert power_heap.pop() == 3
assert power_heap.pop() == 4
assert power_heap.pop() == 5
assert len(power_heap) == 0
print("ok")
""", init_data=init_data)
        self.assertEqual(events[-1]["type"], "done")
        self.assertEqual([event["text"] for event in events if event["type"] == "output"], ["ok\n"])

    def test_custom_min_heap_guards_and_raw_list_is_hidden(self):
        init_data = {"power_cells": [2, 1]}
        for source, name in (
            ("power_heap.pop()\npower_heap.pop()\npower_heap.pop()", "IndexError"),
            ("power_heap.push(0)", "ValueError"),
            ("power_heap.push(-1)", "ValueError"),
            ("power_heap.push(1.5)", "TypeError"),
            ("power_heap.push(True)", "TypeError"),
        ):
            with self.subTest(source=source):
                error = run_program(source, init_data=init_data)[-1]
                self.assertEqual(error["type"], "error")
                self.assertEqual(error["name"], name)
        raw_list_error = run_program("print(power_cells)", init_data=init_data)[-1]
        self.assertEqual((raw_list_error["type"], raw_list_error["name"]), ("error", "NameError"))

    def test_custom_queue_fifo_operations(self):
        events = run_program("""
assert len(q) == 0
q.enqueue(1)
q.enqueue((2, 3))
q.enqueue("last")
assert len(q) == 3
assert q.front() == 1
assert q.dequeue() == 1
assert q.front() == (2, 3)
assert q.dequeue() == (2, 3)
assert q.dequeue() == "last"
assert len(q) == 0
print("ok")
""", init_data={"grid": [[1, 2, 0]]})
        self.assertEqual(events[-1]["type"], "done")
        self.assertEqual([event["text"] for event in events if event["type"] == "output"], ["ok\n"])

    def test_custom_queue_guards_and_constructor_is_hidden(self):
        init_data = {"grid": [[1]]}
        for source, message in (
            ("q.dequeue()", "empty queue"),
            ("q.front()", "empty queue"),
        ):
            with self.subTest(source=source):
                error = run_program(source, init_data=init_data)[-1]
                self.assertEqual((error["type"], error["name"]), ("error", "IndexError"))
                self.assertIn(message, error["message"])
        constructor_error = run_program("CustomQueue()", init_data=init_data)[-1]
        self.assertEqual((constructor_error["type"], constructor_error["name"]),
                         ("error", "NameError"))

    def test_l2_distance_helper_values_for_knn(self):
        events = run_program("""
query = {"x": 0.5, "y": -1.5}
sample = {"x": 3.5, "y": 1.5}
assert l2_distance({"x": 0, "y": 0}, {"x": 3, "y": 4}) == 5.0
assert l2_distance({"x": -2, "y": 7}, {"x": 1, "y": 3}) == 5.0
assert l2_distance(query, query) == 0.0
assert abs(l2_distance(query, sample) - 4.242640687119285) < 1e-12
assert l2_distance(query, sample) == l2_distance(sample, query)
assert query == {"x": 0.5, "y": -1.5} and sample == {"x": 3.5, "y": 1.5}
print("ok")
""", init_data={"_enable_l2_distance": True})
        self.assertEqual(events[-1]["type"], "done")
        self.assertEqual([event["type"] for event in events], ["output", "done"])
        self.assertEqual(events[0]["text"], "ok\n")

    def test_l2_distance_helper_is_level_scoped(self):
        expression = "l2_distance({'x': 0, 'y': 0}, {'x': 3, 'y': 4})"
        for init_data in (None, {}, {"_enable_l2_distance": False}):
            with self.subTest(init_data=init_data):
                error = run_program(expression, init_data=init_data)[-1]
                self.assertEqual((error["type"], error["name"]), ("error", "NameError"))
        flag_error = run_program("print(_enable_l2_distance)",
                                 init_data={"_enable_l2_distance": True})[-1]
        self.assertEqual((flag_error["type"], flag_error["name"]), ("error", "NameError"))

    def test_worker_waits_for_action_acknowledgement(self):
        with session("robot.move_right()\nprint('after')") as (receive, send, connection):
            call = receive()
            self.assertEqual(call["type"], "call")
            self.assertFalse(select.select([connection], [], [], 0.1)[0])
            send({"type": "result", "id": call["id"], "value": True})
            self.assertEqual(receive(), {"type": "output", "text": "after\n"})
            self.assertEqual(receive()["type"], "done")
            send({"type": "close"})

    def test_classify_proxy_forwards_query_index_and_prediction(self):
        with session("answer = robot.classify(3, 1)\nassert answer is True") as (receive, send, _):
            call = receive()
            self.assertEqual(call["type"], "call")
            self.assertEqual(call["method"], "robot.classify")
            self.assertEqual(call["args"], [3, 1])
            send({"type": "result", "id": call["id"], "value": True})
            self.assertEqual(receive(), {"type": "done"})
            send({"type": "close"})

    def test_charge_proxy_forwards_no_arguments(self):
        with session("answer = robot.charge()\nassert answer is True") as (receive, send, _):
            call = receive()
            self.assertEqual(call["type"], "call")
            self.assertEqual(call["method"], "robot.charge")
            self.assertEqual(call["args"], [])
            send({"type": "result", "id": call["id"], "value": True})
            self.assertEqual(receive(), {"type": "done"})
            send({"type": "close"})

    def test_probability_proxies_forward_color_and_optional_feature(self):
        source = """
prior = robot.prior_probability("red")
shape_given = robot.conditional_probability("yellow", shape="triangle")
size_given = robot.conditional_probability("red", size="large")
assert abs(prior - 5 / 12) < 1e-12
assert abs(shape_given - 5 / 9) < 1e-12
assert abs(size_given - 2 / 3) < 1e-12
"""
        with session(source) as (receive, send, _):
            expected = [
                ("robot.prior_probability", ["red"], 5 / 12),
                ("robot.conditional_probability", ["yellow", "triangle", None], 5 / 9),
                ("robot.conditional_probability", ["red", None, "large"], 2 / 3),
            ]
            for method, args, value in expected:
                call = receive()
                self.assertEqual(call["type"], "call")
                self.assertEqual(call["method"], method)
                self.assertEqual(call["args"], args)
                send({"type": "result", "id": call["id"], "value": value})
            self.assertEqual(receive(), {"type": "done"})
            send({"type": "close"})

    def test_game_errors_become_python_exceptions(self):
        with session("robot.move_right()") as (receive, send, _):
            call = receive()
            send({"type": "result", "id": call["id"], "error": "Movement limit exceeded"})
            error = receive()
            self.assertEqual((error["name"], error["line"]), ("RuntimeError", 1))
            send({"type": "close"})

    def test_new_process_has_no_old_variables(self):
        self.assertEqual(run_program("secret = 42")[-1]["type"], "done")
        self.assertEqual(run_program("print(secret)")[-1]["name"], "NameError")


if __name__ == "__main__":
    unittest.main()
