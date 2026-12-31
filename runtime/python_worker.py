"""One player program per process. Standard library only; not a security sandbox."""

import ast
import builtins
import json
import socket
import sys
import traceback

PLAYER_FILE = "<player>"
MAX_MESSAGE = 131072
SNEAK_SCHEDULE_LENGTH = 30


class ProgramLimit(BaseException):
    pass


class Channel:
    def __init__(self, connection):
        self.connection = connection
        self.reader = connection.makefile("rb")
        self.request_id = 0

    def send(self, message):
        data = (json.dumps(message, ensure_ascii=True, allow_nan=False) + "\n").encode()
        if len(data) > MAX_MESSAGE:
            raise ProgramLimit("Message is too large")
        self.connection.sendall(data)

    def receive(self):
        line = self.reader.readline(MAX_MESSAGE + 1)
        if not line or len(line) > MAX_MESSAGE or not line.endswith(b"\n"):
            raise ConnectionError("Game connection closed or message too large")
        return json.loads(line)

    def call(self, method, args):
        self.request_id += 1
        self.send({"type": "call", "id": self.request_id, "method": method, "args": args})
        response = self.receive()
        if response.get("type") != "result" or response.get("id") != self.request_id:
            raise ConnectionError("Unexpected game response")
        if "error" in response:
            raise RuntimeError(response["error"])
        return response.get("value")


class Robot:
    def __init__(self, channel, *, sort_array=None):
        self._channel = channel
        self._sort_array = sort_array

    def _move(self, direction, steps):
        if type(steps) is not int:
            raise TypeError("steps must be an integer")
        if not 0 <= steps <= 100:
            raise ValueError("steps must be between 0 and 100")
        return self._channel.call("robot.move_" + direction, [steps])

    def move_up(self, steps=1):
        return self._move("up", steps)

    def move_down(self, steps=1):
        return self._move("down", steps)

    def move_left(self, steps=1):
        return self._move("left", steps)

    def move_right(self, steps=1):
        return self._move("right", steps)

    def can_move(self, direction):
        if direction not in ("up", "down", "left", "right"):
            raise ValueError("direction must be up, down, left, or right")
        return self._channel.call("robot.can_move", [direction])

    def can_move_up(self):
        return self.can_move("up")

    def can_move_down(self):
        return self.can_move("down")

    def can_move_left(self):
        return self.can_move("left")

    def can_move_right(self):
        return self.can_move("right")

    def rescue(self):
        return self._channel.call("robot.rescue", [])

    def sneak(self, start, length):
        if type(start) is not int or type(length) is not int:
            raise TypeError("start and length must be integers")
        if start < 0:
            raise ValueError("start must be at least 0")
        if length <= 0:
            raise ValueError("length must be at least 1")
        if start + length > SNEAK_SCHEDULE_LENGTH:
            raise ValueError("start + length must be at most 30")
        return self._channel.call("robot.sneak", [start, length])

    def collect(self):
        return self._channel.call("robot.collect", [])

    def target_reached(self):
        return self._channel.call("robot.target_reached", [])

    def goto(self, position):
        if not isinstance(position, (list, tuple)) or len(position) != 2:
            raise TypeError("goto position must be [x, y]")
        target_x, target_y = position
        for value in (target_x, target_y):
            if isinstance(value, bool) or not isinstance(value, (int, float)) or value != int(value):
                raise TypeError("goto position must contain whole numbers")
        target_x = int(target_x)
        target_y = int(target_y)

        while True:
            x, y = self.position
            if x == target_x and y == target_y:
                return True
            if x < target_x:
                moved = self.move_right()
            elif x > target_x:
                moved = self.move_left()
            elif y < target_y:
                moved = self.move_down()
            else:
                moved = self.move_up()
            if not moved:
                return False

    def insert_coin(self, value):
        return self._channel.call("robot.insert_coin", [value])

    def submit(self, *args):
        if self._sort_array is not None:
            if len(args) != 1 or args[0] is not self._sort_array:
                raise RuntimeError("Submit the original array with robot.submit(array) after using array.swap(i, j).")
            # Keep the existing JSON format without charging extra reads on submit.
            return self._channel.call("robot.submit", [self._sort_array._items])
        return self._channel.call("robot.submit", [*args])

    def breakthrough(self, start_index, end_index):
        ## (start, end) is the range on the Array, they are INCLUSIVE!!!
        return self._channel.call("robot.breakthrough", [start_index, end_index])

    @property
    def position(self):
        return tuple(self._channel.call("robot.position", []))

    @property
    def target_position(self):
        return tuple(self._channel.call("robot.target_position", []))

    def scan(self):
        return self._channel.call("robot.scan", [])

    def get_state(self):
        return self._channel.call("robot.get_state", [])

    @property
    def items_remaining(self):
        return self._channel.call("robot.items_remaining", [])

    @property
    def exit_unlocked(self):
        return self._channel.call("robot.exit_unlocked", [])


class CustomList(list):
    def __init__(self, iterable=(), *, channel, positions):
        super().__init__(iterable)   # populate with items
        self._channel = channel
        self._robot = Robot(channel)

        self.start_row = 0
        self.row_margin = 1
        self.board_width = 11

        # This will be initialized with data from Godot Script
        self.positions = positions     # list of coordinates robot Goes to, when It Get/Set an array item


    def _get_position(self, index):
        # to know which grid the robot should Goto when it Get/Set Array items,
        # it recieves the list of coordinate from Godot GameMapScene Script,
        # then look up the list and return the Coordinate.
        if index < 0:
            index += len(self)  # support Negative Index in array, by Players
        if index < len(self.positions):
            return self.positions[index]
        
        raise LookupError("CustomList._get_position() error!")

    def swap(self, index_I, index_J):
        if type(index_I) is not int or type(index_J) is not int:
            raise TypeError("swap indices must be integers")
            
        # 1. 通知 Godot 播放交换动画，并真正修改 Godot 里的 array_values
        self._channel.call("array.swap", [index_I, index_J])
        
        # 2. 同步 Python 内存中的底层数据（不触发额外的 __getitem__ 和 __setitem__）
        # 使用 list.__getitem__ 和 list.__setitem__ 直接操作底层 C 数组
        val_i = list.__getitem__(self, index_I)
        val_j = list.__getitem__(self, index_J)
        list.__setitem__(self, index_I, val_j)
        list.__setitem__(self, index_J, val_i)

    def __getitem__(self, index):
        if isinstance(index, slice):
            raise TypeError("Slice is not allowed! Please use array[i] with a single integer.")

        print(f"[read] index={index}")

        position = self._get_position(index)
        
        self._robot.goto(position)
        self._channel.call("array.__getitem__", [index])
        self._channel.call("_wait", [])
        
        value = super().__getitem__(index)
        # You can transform the value here, e.g. type coercion
        return value

    def __setitem__(self, index, value):
        ## player should now use .swap in sorting levels Instead
        raise SyntaxError("Use array.swap(i, j) instead!")

        print(f"[write] index={index} value={value!r}")
        position = self._get_position(index)
        self._robot.goto(position)
        
        # Validation
        # ONLY int/floats are allowed to be in CustomList
        if not isinstance(value, int) and not isinstance(value, float):
            raise TypeError(f"Only ints/floats allowed, got {type(value).__name__}")

        self._channel.call("array.__setitem__", [index, value])
        super().__setitem__(index, value)


class SortingArray:
    """Expose only counted reads and swaps, without inheriting list operations."""

    __slots__ = ("_items",)

    def __init__(self, items):
        self._items = items

    def __len__(self):
        return len(self._items)

    def __repr__(self):
        # Printing reveals the values, so it follows the same counted read path.
        return repr(list(self))

    def _index(self, index):
        if type(index) is not int:
            raise TypeError("Use a single integer index, such as array[i].")
        if not -len(self) <= index < len(self):
            raise IndexError("array index out of range")
        return index if index >= 0 else len(self) + index

    def __getitem__(self, index):
        return self._items[self._index(index)]

    def __setitem__(self, index, value):
        raise TypeError("Use array.swap(i, j) to change the array.")

    def swap(self, i, j):
        i, j = self._index(i), self._index(j)
        if i != j:
            self._items.swap(i, j)


class Tower:
    def __init__(self, channel):
        self._channel = channel

    def move(self, from_pillar, to_pillar):
        if type(from_pillar) is not int or type(to_pillar) is not int:
            raise TypeError("pillar index must be an integer")
        if not (0 <= from_pillar <= 2 and 0 <= to_pillar <= 2):
            raise ValueError("pillar index must be 0, 1, or 2")
        return self._channel.call("tower.move", [from_pillar, to_pillar])


class Board:
    def __init__(self, channel):
        self._channel = channel

    def place(self, x, y):
        if type(x) is not int or type(y) is not int:
            raise TypeError("x and y must be integers")
        return self._channel.call("board.place", [x, y])

    def revert(self):
        return self._channel.call("board.revert", [])

    def has_conflict(self):
        return self._channel.call("board.has_conflict", [])

    def submit(self):
        # 如果报错，channel.call 会自动 raise RuntimeError
        return self._channel.call("board.submit", [])

def check_source(source, *, manual_sort=False):
    if not source.strip():
        raise SyntaxError("Please enter some Python code")
    tree = ast.parse(source, filename=PLAYER_FILE)
    for node in ast.walk(tree):
        message = None
        if isinstance(node, (ast.Import, ast.ImportFrom)):
            message = "Imports are not available. Use Python basics and robot instead."
        elif isinstance(node, (ast.Attribute, ast.MatchClass)):
            # Class patterns also read attributes, even without a dotted expression.
            attrs = node.kwd_attrs if isinstance(node, ast.MatchClass) else (node.attr,)
            if manual_sort and "sort" in attrs:
                message = ".sort() is disabled. Use loops and array.swap(i, j) to sort the array."
            elif any(attr.startswith("_") for attr in attrs):
                message = "Private attributes are not available."
        elif isinstance(node, ast.Name) and node.id.startswith("__"):
            message = "Internal names are not available."
        if message:
            raise SyntaxError(message, (PLAYER_FILE, node.lineno, node.col_offset + 1,
                                        source.splitlines()[node.lineno - 1]))
    return compile(tree, PLAYER_FILE, "exec")


def execute(source, channel, max_steps=100000, max_output=16000, init_data = None):
    output_count = 0
    steps = 0

    def player_print(*values, sep=" ", end="\n", flush=False):
        nonlocal output_count
        if sep is None:
            sep = " "
        if end is None:
            end = "\n"
        if not isinstance(sep, str) or not isinstance(end, str):
            raise TypeError("sep and end must be strings")
        text = sep.join(str(value) for value in values) + end
        output_count += len(text)
        if output_count > max_output:
            raise ProgramLimit("Output limit exceeded")
        if text:
            channel.send({"type": "output", "text": text})

    def blocked_sorted(*args, **kwargs):
        raise RuntimeError("sorted() is disabled. Use loops and array.swap(i, j) to sort the array.")

    def trace(frame, event, arg):
        nonlocal steps
        if frame.f_code.co_filename == PLAYER_FILE:
            # Opcode events also count one-line loops and expressions.
            frame.f_trace_opcodes = True
            if event == "opcode":
                steps += 1
                if steps > max_steps:
                    raise ProgramLimit("Execution step limit exceeded; check your loops")
        return trace

    names = """
        abs all any bin bool chr dict divmod enumerate filter float format frozenset
        hex int isinstance issubclass iter len list map max min next oct ord pow
        range repr reversed round set slice str sum tuple type callable zip
        object property staticmethod classmethod super __build_class__
        Exception ArithmeticError AssertionError AttributeError IndexError KeyError
        LookupError NameError NotImplementedError OverflowError RuntimeError
        StopIteration TypeError ValueError ZeroDivisionError
    """.split()
    allowed = {name: getattr(builtins, name) for name in names}
    allowed["print"] = player_print
    allowed["sorted"] = blocked_sorted
    init_data = init_data or {}
    manual_sort = init_data.get("_manual_sort", False)
    game_array = None
    if "array" in init_data:
        game_array = CustomList(init_data["array"], channel=channel,
                                positions=init_data["_goto_coordinates"])
        if manual_sort:
            game_array = SortingArray(game_array)
    namespace = {
        "__builtins__": allowed,
        "__name__": "__player__",
        "robot": Robot(channel, sort_array=game_array if manual_sort else None),
    }
    for key, value in init_data.items():
        if key in ("_goto_coordinates", "_manual_sort"):
            continue
        if key == "array":
            value = game_array
        elif key == "tower":
            value = Tower(channel)
        elif key == "board":
            value = Board(channel)
        namespace[key] = value

    try:
        program = check_source(source, manual_sort=manual_sort)
        sys.settrace(trace)
        exec(program, namespace, namespace)
    finally:
        sys.settrace(None)


def error_details(error):
    if isinstance(error, SyntaxError):
        line, column = error.lineno or 0, error.offset or 0
        message = error.msg
    else:
        frames = [frame for frame in traceback.extract_tb(error.__traceback__)
                  if frame.filename == PLAYER_FILE]
        line = frames[-1].lineno if frames else 0
        column = 0
        message = str(error)
    return {"type": "error", "name": type(error).__name__, "message": message[:2000],
            "line": line, "column": column}


def main():
    port, token = int(sys.argv[1]), sys.argv[2]
    with socket.create_connection(("127.0.0.1", port), timeout=10) as connection:
        connection.settimeout(None)
        channel = Channel(connection)
        channel.send({"type": "hello", "token": token})
        request = channel.receive()
        if request.get("type") != "run":
            return
        try:
            execute(
                request["source"], 
                channel, 
                request.get("max_steps", 100000),
                request.get("max_output", 16000),
                request.get("init_data"),           # NEW
            )
        except BaseException as error:
            channel.send(error_details(error))
        else:
            channel.send({"type": "done"})
        # Wait until Godot has consumed the terminal message before exiting.
        try:
            channel.receive()
        except (ConnectionError, OSError):
            pass


if __name__ == "__main__":
    main()
