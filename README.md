# FYP (YIKE 3)
HKUST FYP YIKE 3, programming game

Programming Game about basic programming/AI/Data analysis

Players submit basic Python code and call the provided `robot` object. Each
submission runs in a fresh CPython worker process; players do not need any
third-party package. Imports are rejected. Calling the built-in `sorted()`
raises a `RuntimeError` with a hint about manual sorting.

## Playing the campaign

The level picker and Next Level share the mission IDs in `level_catalog.gd`.
The playable sequence is 1–17, 20, 21. After 21 the player returns to Hard.
To add a level, register its scene and script in the catalog and add its
mission and starter to `level.gd`. Leave unreleased IDs out of the catalog.

Submit and Retry restart the displayed puzzle and keep the player's source.
Reset rerolls randomized puzzles. Reset Code restores the provided starter.
The maze always runs the code visible in the editor. On levels 11 and 12,
copying, printing and searching the array count towards the read limit.

## Player code editor

The code entry box uses `CodeEdit` with Python syntax highlighting, a monospace
font and line numbers. Enter preserves the current indentation and adds one
four-space level after a block colon or an opening bracket. Tab indents and
Shift+Tab dedents, including selected lines. Comment and string delimiters prevent
colons inside them from triggering block indentation. Reset Code restores the
level's example; editing remains disabled while player code is running.

To verify editing behavior and the Python integration:

```text
godot --headless --path . --script tests/test_campaign.gd
godot --headless --path . --script tests/test_player_code_edit.gd
godot --headless --path . --script tests/test_sorting_levels.gd
python -m unittest discover -s tests -p test_python_worker.py
```

## Sorting levels

Levels 13 and 14 require handwritten sorting. Read elements with `array[i]`
or a loop and use `array.swap(i, j)` to move them. Iteration and copying
count as reads. These levels also disable `.sort()` on temporary lists.
Submit the original array with `robot.submit(array)`. Godot checks that the
board and submitted values both match the answer after reads and swaps.

## Python runtime

```python
for i in range(5):
    robot.move_right()
robot.move_down(4)
print(robot.position)
robot.rescue()
```

`robot.move_up/down/left/right(steps=1)` returns whether the requested movement
finished. `robot.can_move("up")` and the directional variants query the live
board. `robot.position` returns `(x, y)`. `robot.rescue()` returns true only
while standing on the target and opens the completion dialog.

Godot and Python use a local JSON Lines connection. Python waits for every game
API reply, so loops such as `while robot.can_move_right(): robot.move_right()`
always read the actual post-animation board state. Stop and Reset terminate the
worker and cancel delayed movement callbacks. The runtime limits source size,
Python steps, output, API calls, movement steps and elapsed time.

Development requires Python 3.10+ on PATH. To use a different interpreter, set
the `FYP_PYTHON` environment variable to its executable. For desktop export,
include `runtime/python_worker.py` as a non-resource file and distribute a full
CPython runtime in `runtime/python/` if Python is not already installed.

<h1> Class Diagram of a Level </h1>
<img src="documentation/Level class diagram.png" alt="class diagram loading FAILED" width="800"/>

<h2> Level </h2>
consist of UI/button/labels

has a Game_Map_Scene

calls functions of Game_Map_Scene to execute code/reset level/refresh Hint

<h2> Game_Map_Scene </h2>
purpose: to manage the 2D world that shows character/animations/etc.

also manages audio/animation/win condition checking

Has a Compiler for parsing/processing code,
recieving structured/formatted instruction from compiler to perform further tasks
(e.g. audio/animation/etc.,)

Send Warning Signals to Level for displaying message when Player Bumped Wall/ Lost Boss Fight/etc.

(this signal is NOT for python compiling ERROR)

(I guess this class is gonna be the most large/complicated)

<h3> Game_Map_Scene_Level_1 </h3>
Inherits Game_Map_Scene,
Is the Game_Map_Scene for level 1

implements function for code execution/etc.

Future Plan: store level-specific info in inherited scene class (e.g. Hints, implementation of code execution/reset function, etc.)

<h3>
Hierarchy of levels (關卡) scripts and .tscn

(not to be confused with the class with name "level")
</h3>

<ul>
    <li>level 1</li>
    <li>level 2</li>
    <li>
    (all levels from 1 to 10 inclusive has their own seperate scene and script, although they share some similarities)
    </li>
    <li>
    Sorting and Searching Array Levels (11-14) (NOT Implemented Yet)
    </li>
    <ul>
        <li>Linear Search</li>
        <li>Binary Search</li>
        <li>Bubble Sort</li>
        <li>Quick Sort</li>
        <li>
        (they share same .tscn; while scripts bases on same base class)
        </li>
    </ul>
</ul>

<h2> Compiler </h2>
Recieves Raw, unprocessed code inputted by user (from Game_Map_Scene)
Returns List of instructions to Game_Map_Scene
(e.g. move_up, move_down, etc.)

<h3>New Features:</h3>
<ul>
    <li>in the godot script, while Calling Compiler to execute code, You Can Now add python varibles in Player's Code Namespace!</li>
    <li>Application: You can Initialize Random Values in your godot script, then let the user be able to Access those Values!</li>
    <li>Types of Variables include:</li>
    <ul>
        <li>int</li>
        <li>float</li>
        <li>string</li>
        <li>list</li>
        <li>2d list</li>
        <li>it's very flexible! Try It Out!</li>
    </ul>
</ul>
<br></br>

<h1>Implementing Scene Transition</h1>
To switch among scene like:
<ul>
    <li>start menu</li>
    <li>level seletion menu</li>
    <li>different levels</li>
</ul>

we use a Global Autoload object, <b><i>SceneManager</i></b> to manage the transition

e.g.
functions like
<ul>
    <li>goto_start_menu()</li>
    <li>goto_level_seletion()</li>
    <li>goto_level()</li>
</ul>

are used by the scenes above to switch to other scenes.

<h1>usage of signals</h1>
<h2>GameMapScene to Level</h2>
level completion signal are broadcasted from GameMapScene, then recieved by Level (node).
<br></br>
it is used for showing level completion message (confirmation modal), and asking player to go to next level (or stay at the level)
<br></br>
Also, warning signal are broadcasted from GameMapScene, then recieved by Level (node).
<br></br>
it is used for showing a warning message in the Hint Label when something goes wrong during a level, such as the robot bumping into a wall, falling into a hole, losing a boss fight, or being caught by an enemy.

<h2>ConfirmationModal to Level</h2>
after asking player to choose if they go to next level, a ConfirmationModal is shown.

it will send signal about player choice, then Level node can take corresponding action.

(call SceneManager/Hide ConfirmationModal)

<h1>Acknowledgement and License</h1>

<h2>Godot Engine</h2>

This game is developed using the Godot Engine.

Copyright (c) 2014-present Godot Engine contributors.  
Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

<a href = "https://godotengine.org/license/"> Link to License </a>

<h2>Python</h2>

The in-game code interpreter is implemented using Python®.

The full Python license stack is included in `PYTHON_LICENSE.txt`.

Python is a registered trademark of the Python Software Foundation.
