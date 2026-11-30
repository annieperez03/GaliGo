`default_nettype none

module hvsync_generator (
    input  wire       clk,
    input  wire       reset,
    output reg        hsync,
    output reg        vsync,
    output wire       display_on,
    output reg  [9:0] hpos,
    output reg  [9:0] vpos
);

    // Parámetros estándar VGA 640x480 @ 60 Hz (25.175 MHz)
    localparam H_DISPLAY = 640;
    localparam H_FRONT   = 16;
    localparam H_SYNC    = 96;
    localparam H_BACK    = 48;
    localparam H_MAX     = H_DISPLAY + H_FRONT + H_SYNC + H_BACK - 1; // 799

    localparam V_DISPLAY = 480;
    localparam V_FRONT   = 10;
    localparam V_SYNC    = 2;
    localparam V_BACK    = 33;
    localparam V_MAX     = V_DISPLAY + V_FRONT + V_SYNC + V_BACK - 1; // 524

    wire hmaxxed = (hpos == H_MAX);
    wire vmaxxed = (vpos == V_MAX);

    always @(posedge clk) begin
        if (reset) begin
            hpos <= 10'd0;
        end else if (hmaxxed) begin
            hpos <= 10'd0;
        end else begin
            hpos <= hpos + 10'd1;
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            vpos <= 10'd0;
        end else if (hmaxxed) begin
            if (vmaxxed)
                vpos <= 10'd0;
            else
                vpos <= vpos + 10'd1;
        end
    end

    // Polaridad negativa estándar VGA para HSYNC y VSYNC
    always @(posedge clk) begin
        if (reset) begin
            hsync <= 1'b1;
            vsync <= 1'b1;
        end else begin
            hsync <= ~((hpos >= (H_DISPLAY + H_FRONT)) &&
                       (hpos <  (H_DISPLAY + H_FRONT + H_SYNC)));
            vsync <= ~((vpos >= (V_DISPLAY + V_FRONT)) &&
                       (vpos <  (V_DISPLAY + V_FRONT + V_SYNC)));
        end
    end

    assign display_on = (hpos < H_DISPLAY) && (vpos < V_DISPLAY);

endmodule