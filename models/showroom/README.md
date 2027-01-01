# Showroom

Every car on one floor, to look over, write notes on and mark as fine. It needs Godot 4:

    bin/blender-export cars   # once, for the .glb files it shows
    bin/showroom

| Key | |
| --- | --- |
| Click | Open a car |
| Drag, Shift+drag, wheel | Turn, move, zoom |
| Left, Right | The car before or after |
| 1 to 6 | Front, side, rear, top, front 3/4, rear 3/4 |
| N, U | Write a note, take the last one back |
| O | Fine as it is; its notes are done. Again to undo |
| B | The car as it was at the last note or O, and as it is now |
| L, W, C | Low detail, wireframe, paint colour |
| H | The lights, one after another: headlights, brakes, turn signals, fog lights, reverse, off |
| P | Pop-up headlights up and down, on a car that has them |
| T | The name of every lamp |
| X | Pull the car apart: everything that can come off it |
| Esc | Back to all the cars, then close |

Lines on the floor are a metre apart. Export a car again (`bin/blender-export rocket`) and the
open window shows the new one within a second or two.

Notes are in `models/showroom/reviews/reviews.json`, which git ignores: the text, the camera, and a
picture of what was on screen. `"done": true` takes a note off the car.

`bin/showroom --check --cars <copy of dist/models/cars> --reviews <empty folder>` goes through
all of it by itself, and overwrites a car in that copy.
