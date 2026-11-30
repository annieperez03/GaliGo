<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

**GaliGo** is a 640x480 @ 60 Hz hardware VGA side-scroller game written in pure Verilog without framebuffers or external memory, designed to fit inside a single 1x2 Tiny Tapeout tile.

The player guides Galileo across a pixel-art landscape inspired by **Universidad Galileo** and **Guatemala**, featuring Volcán de Agua, Volcán de Fuego, the Santa Catalina Arch, the Universidad Galileo campus building, the Guatemalan flag, Tikal Temple I, and an animated flying Quetzal.

### Obstacles & Game Mechanics
* **3 Height Levels:**
  * **Low (Ground):** Nuts/Gears, Electrolytic Capacitors (detonate on contact), and Tesla Coils with animated electric arcs (jump over).
  * **Mid:** Nuts, Capacitors, and animated Quadcopter Drones (jump over or duck under).
  * **High:** Nuts, Capacitors, Drones, and Galileo's 64 px Pendulum (duck under).
* **Progressive Difficulty & HUD:** Game speed increases automatically every 50 points, tracked by a 4-digit BCD score counter in the top-right corner, alongside centered `PAUSE` and `GAME OVER` banners.
* **Hardware Input Conditioning:** Includes 2-stage synchronizers, hysteresis debouncing, support for both active-high (pull-down) and active-low (pull-up) pushbuttons, and a switch toggle mode.

## How to test

1. Connect a **Tiny VGA Pmod** to the dedicated output port (`uo_out[7:0]`).
2. Configure the input clock (`clk`) to **25.175 MHz** (standard 640x480 VGA pixel clock) and pulse `rst_n` low to initialize the game.
3. Use `ui_in[3:0]` for gameplay controls:
   * `ui_in[0]`: Restart game
   * `ui_in[1]`: Jump
   * `ui_in[2]`: Duck (on ground) / Fast-fall (in mid-air)
   * `ui_in[3]`: Pause / Resume
4. Optional configuration switches (`ui_in[7:4]`):
   * `ui_in[4]`: God mode (invincibility for testing)
   * `ui_in[5]`: Hard mode (higher initial speed)
   * `ui_in[6]`: Active-low polarity (for pull-up buttons)
   * `ui_in[7]`: Switch mode (triggers actions on any state toggle instead of rising edge)

## External hardware

* **Tiny VGA Pmod** connected to `uo_out` for RGB222 video output.
* Up to 4 pushbuttons or DIP switches connected to `ui_in[3:0]` (plus optional configuration switches on `ui_in[7:4]`).

List external hardware used in your project (e.g. PMOD, LED display, etc), if any
