`default_nettype none

module tt_um_annieperez03_GaliGo (
    input  wire [7:0] ui_in,    // [0]Reiniciar [1]Saltar [2]Agachar [3]Pausa [4]Invencible [5]Difícil [6]Pull-up [7]Modo Switch
    output wire [7:0] uo_out,   // Salidas dedicadas: Tiny VGA Pmod
    input  wire [7:0] uio_in,   // IOs: Ruta de entrada
    output wire [7:0] uio_out,  // IOs: Ruta de salida
    output wire [7:0] uio_oe,   // IOs: Habilitación de salida
    input  wire       ena,      // Siempre 1 cuando el diseño está encendido
    input  wire       clk,      // Reloj de píxel 25.175 MHz
    input  wire       rst_n     // Reset activo en bajo
);

    // =========================================================================
    // 1. PARÁMETROS DE CALIBRACIÓN (Escala x2: Sprites de 32x40 y 32x32 px)
    // =========================================================================
    localparam [9:0] GROUND_Y         = 10'd420; // Altura del suelo
    localparam [9:0] GALILEO_X        = 10'd90;  // Posición X fija de Galileo
    localparam [9:0] GALILEO_GROUND_Y = 10'd380; // Y de pie (420 - 40px)
    localparam [9:0] GALILEO_DUCK_Y   = 10'd396; // Y agachado (420 - 24px)

    // Alturas calibradas para los 3 niveles de obstáculos
    localparam [9:0] OBS_GND_Y        = 10'd388; // Nivel 0 (Bajo): solo saltar
    localparam [9:0] OBS_MID_Y        = 10'd366; // Nivel 1 (Medio): saltar o agacharse
    localparam [9:0] OBS_HIGH_Y       = 10'd358; // Nivel 2 (Alto, 32px): agacharse
    localparam [9:0] OBS_PEND_Y       = 10'd324; // Nivel 2 (Alto, Péndulo 64px): solo agacharse

    localparam signed [5:0] JUMP_IMPULSE  = -6'sd8;  // Impulso calibrado para los 3 niveles
    localparam [5:0]        DUCK_DURATION = 6'd45;   // Tiempo agachado (~0.75 s a 60 Hz)
    localparam [3:0]        BASE_SPEED    = 4'd4;    // Velocidad inicial normal (px/cuadro)
    localparam [3:0]        HARD_SPEED    = 4'd6;    // Velocidad inicial modo difícil
    localparam [3:0]        MAX_SPEED     = 4'd10;   // Velocidad máxima (px/cuadro)
    localparam [10:0]       MIN_OBS_GAP   = 11'd220; // Distancia mínima segura entre obstáculos

    // =========================================================================
    // 2. PALETA DE COLORES (2 bits por canal: R[1:0], G[1:0], B[1:0])
    // =========================================================================
    localparam [5:0] COL_BLACK      = {2'b00, 2'b00, 2'b00}; // Negro
    localparam [5:0] COL_SKY        = {2'b01, 2'b10, 2'b11}; // Cielo celeste
    localparam [5:0] COL_SKY_OVER   = {2'b11, 2'b01, 2'b01}; // Cielo rojizo (Game Over)
    localparam [5:0] COL_WHITE      = {2'b11, 2'b11, 2'b11}; // Nubes, barba, HUD, texto
    localparam [5:0] COL_GRAY_LIGHT = {2'b10, 2'b10, 2'b10}; // Piedra Tikal, metal capacitor/tesla/dron
    localparam [5:0] COL_GRAY_DARK  = {2'b01, 2'b01, 2'b01}; // Ventanas, cuerpo capacitor, base tesla
    localparam [5:0] COL_BRONZE     = {2'b10, 2'b01, 2'b00}; // Fachada edificio, cobre bobina Tesla
    localparam [5:0] COL_GOLD       = {2'b11, 2'b10, 2'b00}; // Dorado U. Galileo, Arco, Péndulo, rayos
    localparam [5:0] COL_SKIN       = {2'b11, 2'b10, 2'b01}; // Rostro / beige claro del edificio
    localparam [5:0] COL_ROBE       = {2'b00, 2'b01, 2'b11}; // Azul U. Galileo / túnica / cuerpo dron
    localparam [5:0] COL_GRASS      = {2'b00, 2'b11, 2'b00}; // Césped y plumaje del Quetzal
    localparam [5:0] COL_PINE       = {2'b00, 2'b10, 2'b00}; // Árboles y arbustos
    localparam [5:0] COL_VOLCANO    = {2'b01, 2'b01, 2'b10}; // Volcanes azul violáceo
    localparam [5:0] COL_WOOD       = {2'b01, 2'b00, 2'b00}; // Café oscuro (techo, troncos, zapatos)
    localparam [5:0] COL_WINDOW     = {2'b00, 2'b10, 2'b11}; // Celeste bandera GT
    localparam [5:0] COL_RED        = {2'b11, 2'b00, 2'b00}; // Rojo carmesí (Quetzal, explosión, LED dron)

    // =========================================================================
    // 3. SEÑALES VGA, SINCRONIZACIÓN Y FILTRO ANTIRREBOTES POR HISTÉRESIS
    // =========================================================================
    wire       hsync, vsync, display_on;
    wire [9:0] hpos, vpos;
    reg [1:0] R, G, B;
    reg       hsync_d, vsync_d;

    hvsync_generator hvsync_gen (
        .clk        (clk),
        .reset      (~rst_n),
        .hsync      (hsync),
        .vsync      (vsync),
        .display_on (display_on),
        .hpos       (hpos),
        .vpos       (vpos)
    );

    assign uo_out  = {hsync_d, B[0], G[0], R[0], vsync_d, B[1], G[1], R[1]};
    assign uio_out = 8'b0;
    assign uio_oe  = 8'b0;

    wire _unused = &{ena, uio_in, 1'b0};

    reg vsync_prev;
    wire frame_tick = vsync && !vsync_prev;

    // Sincronizador de 2 etapas para los 8 pines de entrada
    reg [7:0] ui_meta, ui_sync;

    wire god_mode    = ui_sync[4];
    wire hard_mode   = ui_sync[5];
    wire active_low  = ui_sync[6];
    wire switch_mode = ui_sync[7];

    // Ajuste de polaridad para botones físicos (soporta pull-down y pull-up)
    wire [3:0] btn_in = ui_sync[3:0] ^ {4{active_low}};

    // Filtro antirrebotes de 2 muestras a 60 Hz (~16.7 a 33.3 ms de estabilidad)
    reg  [3:0] btn_s1;
    reg  [3:0] btn_clean;
    wire [3:0] btn_next = (btn_in & btn_s1) | (btn_clean & (btn_in | btn_s1));

    // Detección híbrida: flanco de subida (pulsadores) o cambio de estado (switches)
    wire [3:0] btn_pressed = switch_mode ? (btn_next ^ btn_clean) : (btn_next & ~btn_clean);

    wire restart_pressed = btn_pressed[0];
    wire jump_pressed    = btn_pressed[1];
    wire duck_pressed    = btn_pressed[2];
    wire pause_pressed   = btn_pressed[3];

    // =========================================================================
    // 4. ESTADO DEL JUEGO, VELOCIDAD PROGRESIVA, FÍSICA, LFSR Y PUNTAJE BCD
    // =========================================================================
    reg        game_over;
    reg        paused;
    reg [5:0]  frame_cnt;
    reg [9:0]  galileo_y;
    reg signed [5:0] galileo_vy;
    reg [5:0]  duck_timer;
    reg [10:0] obs1_x, obs2_x;
    reg [1:0]  obs1_lvl, obs2_lvl;   // 2'd0: Bajo, 2'd1: Medio, 2'd2: Alto
    reg [1:0]  obs1_type, obs2_type; // Variante permitida en cada nivel
    reg        obs1_exploded, obs2_exploded;
    reg [7:0]  lfsr;
    reg [4:0]  scroll_x;

    reg [3:0] score_0, score_1, score_2, score_3;

    // Velocidad dinámica: sube +1 cada 50 puntos hasta MAX_SPEED
    wire [3:0] base_spd   = hard_mode ? HARD_SPEED : BASE_SPEED;
    wire [4:0] speed_step = {score_2, 1'b0} + ((score_1 >= 4'd5) ? 5'd1 : 5'd0);
    wire [4:0] raw_speed  = {1'b0, base_spd} + speed_step;
    wire [3:0] cur_speed  = (score_3 != 4'd0 || raw_speed >= {1'b0, MAX_SPEED})
                            ? MAX_SPEED : raw_speed[3:0];

    wire on_ground  = (galileo_y >= GALILEO_GROUND_Y);
    wire is_ducking = (duck_timer > 6'd0) && on_ground && !game_over;

    // Caja de colisión (AABB) de Galileo (32x40 de pie / 32x24 agachado)
    wire [9:0] gal_y_top = is_ducking ? GALILEO_DUCK_Y : (galileo_y + 10'd2);
    wire [9:0] gal_y_bot = is_ducking ? GROUND_Y       : (galileo_y + 10'd38);

    // Péndulo ocurre únicamente cuando nivel == 2 (Alto) y tipo == 3
    wire obs1_is_pend = (obs1_lvl == 2'd2) && (obs1_type == 2'd3);
    wire obs2_is_pend = (obs2_lvl == 2'd2) && (obs2_type == 2'd3);

    // Coordenadas Y y alturas según el nivel de cada obstáculo
    wire [9:0] obs1_y = obs1_is_pend       ? OBS_PEND_Y :
                        (obs1_lvl == 2'd2) ? OBS_HIGH_Y :
                        (obs1_lvl == 2'd1) ? OBS_MID_Y  : OBS_GND_Y;
    wire [9:0] obs1_h = obs1_is_pend       ? 10'd64     : 10'd32;

    wire [9:0] obs2_y = obs2_is_pend       ? OBS_PEND_Y :
                        (obs2_lvl == 2'd2) ? OBS_HIGH_Y :
                        (obs2_lvl == 2'd1) ? OBS_MID_Y  : OBS_GND_Y;
    wire [9:0] obs2_h = obs2_is_pend       ? 10'd64     : 10'd32;

    // Colisión AABB (margen de 4 px arriba y abajo)
    wire hit_obs1 = (obs1_x >= (GALILEO_X - 11'd24)) &&
                    (obs1_x <= (GALILEO_X + 11'd24)) &&
                    (gal_y_bot > obs1_y + 10'd4) &&
                    (gal_y_top < obs1_y + obs1_h - 10'd4);

    wire hit_obs2 = (obs2_x >= (GALILEO_X - 11'd24)) &&
                    (obs2_x <= (GALILEO_X + 11'd24)) &&
                    (gal_y_bot > obs2_y + 10'd4) &&
                    (gal_y_top < obs2_y + obs2_h - 10'd4);

    wire hit_obstacle = hit_obs1 || hit_obs2;

    wire signed [10:0] next_y_signed = $signed({1'b0, galileo_y}) + {{5{galileo_vy[5]}}, galileo_vy};

    // Generadores de nivel aleatorio (0: Bajo, 1: Medio, 2: Alto)
    wire [1:0] next_lvl1 = (lfsr[1:0] == 2'd3) ? {1'b0, frame_cnt[0]} : lfsr[1:0];
    wire [1:0] next_lvl2 = (lfsr[4:3] == 2'd3) ? {1'b1, frame_cnt[1]} : lfsr[4:3];

    always @(posedge clk) begin
        if (!rst_n) begin
            vsync_prev    <= 1'b0;
            ui_meta       <= 8'b0;
            ui_sync       <= 8'b0;
            btn_s1        <= 4'b0;
            btn_clean     <= 4'b0;
            game_over     <= 1'b0;
            paused        <= 1'b0;
            frame_cnt     <= 6'd0;
            galileo_y     <= GALILEO_GROUND_Y;
            galileo_vy    <= 6'sd0;
            duck_timer    <= 6'd0;
            obs1_x        <= 11'd660;
            obs2_x        <= 11'd980;
            obs1_lvl      <= 2'd0; // Nivel Bajo: Bobina Tesla
            obs2_lvl      <= 2'd1; // Nivel Medio: Dron
            obs1_type     <= 2'd2;
            obs2_type     <= 2'd2;
            obs1_exploded <= 1'b0;
            obs2_exploded <= 1'b0;
            lfsr          <= 8'hA5;
            scroll_x      <= 5'd0;
            score_0       <= 4'd0;
            score_1       <= 4'd0;
            score_2       <= 4'd0;
            score_3       <= 4'd0;
        end else begin
            vsync_prev <= vsync;
            ui_meta    <= ui_in;
            ui_sync    <= ui_meta;

            if (frame_tick) begin
                btn_s1    <= btn_in;
                btn_clean <= btn_next;
                lfsr      <= {lfsr[6:0], lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]};

                if (restart_pressed) begin
                    game_over     <= 1'b0;
                    paused        <= 1'b0;
                    galileo_y     <= GALILEO_GROUND_Y;
                    galileo_vy    <= 6'sd0;
                    duck_timer    <= 6'd0;
                    obs1_x        <= 11'd660;
                    obs2_x        <= 11'd980;
                    obs1_lvl      <= 2'd0;
                    obs2_lvl      <= next_lvl2;
                    obs1_type     <= lfsr[3:2];
                    obs2_type     <= lfsr[6:5];
                    obs1_exploded <= 1'b0;
                    obs2_exploded <= 1'b0;
                    score_0       <= 4'd0;
                    score_1       <= 4'd0;
                    score_2       <= 4'd0;
                    score_3       <= 4'd0;
                end else if (pause_pressed && !game_over) begin
                    paused <= ~paused;
                end else if (!game_over && !paused) begin
                    frame_cnt <= frame_cnt + 6'd1;
                    scroll_x  <= scroll_x + {1'b0, cur_speed};

                    // --- Temporizador de Agacharse ---
                    if (jump_pressed && on_ground) begin
                        duck_timer <= 6'd0;
                    end else if (duck_pressed && on_ground) begin
                        duck_timer <= DUCK_DURATION;
                    end else if (duck_timer > 6'd0) begin
                        duck_timer <= duck_timer - 6'd1;
                    end

                    // --- Física de Salto, Gravedad y Caída Rápida ---
                    if (jump_pressed && on_ground) begin
                        galileo_vy <= JUMP_IMPULSE;
                        galileo_y  <= GALILEO_GROUND_Y - 10'd1;
                    end else if (!on_ground || (galileo_vy < 6'sd0)) begin
                        if (next_y_signed >= $signed({1'b0, GALILEO_GROUND_Y})) begin
                            galileo_y  <= GALILEO_GROUND_Y;
                            galileo_vy <= 6'sd0;
                        end else begin
                            galileo_y <= next_y_signed[9:0];
                            if (!switch_mode && btn_next[2]) begin
                                if (galileo_vy < 6'sd9) galileo_vy <= galileo_vy + 6'sd1;
                            end else if (frame_cnt[0]) begin
                                galileo_vy <= galileo_vy + 6'sd1;
                            end
                        end
                    end

                    // --- Movimiento y Respawn Aleatorio del Obstáculo 1 ---
                    if (obs1_x <= {7'b0, cur_speed}) begin
                        obs1_lvl      <= next_lvl1;
                        obs1_type     <= lfsr[3:2] ^ {1'b0, frame_cnt[1]};
                        obs1_exploded <= 1'b0;
                        if (obs2_x > 11'd420) begin
                            obs1_x <= obs2_x + MIN_OBS_GAP + {4'b0, lfsr[6:0]};
                        end else begin
                            obs1_x <= 11'd640 + {3'b0, lfsr};
                        end
                    end else begin
                        obs1_x <= obs1_x - {7'b0, cur_speed};
                    end

                    // --- Movimiento y Respawn Aleatorio del Obstáculo 2 ---
                    if (obs2_x <= {7'b0, cur_speed}) begin
                        obs2_lvl      <= next_lvl2;
                        obs2_type     <= lfsr[6:5] ^ {frame_cnt[0], 1'b0};
                        obs2_exploded <= 1'b0;
                        if (obs1_x > 11'd420) begin
                            obs2_x <= obs1_x + MIN_OBS_GAP + {4'b0, lfsr[7:1]};
                        end else begin
                            obs2_x <= 11'd640 + {3'b0, lfsr ^ 8'h5A};
                        end
                    end else begin
                        obs2_x <= obs2_x - {7'b0, cur_speed};
                    end

                    // --- Incremento de Puntaje BCD ---
                    if (frame_cnt[2:0] == 3'b111) begin
                        if (score_0 == 4'd9) begin
                            score_0 <= 4'd0;
                            if (score_1 == 4'd9) begin
                                score_1 <= 4'd0;
                                if (score_2 == 4'd9) begin
                                    score_2 <= 4'd0;
                                    if (score_3 != 4'd9) score_3 <= score_3 + 4'd1;
                                end else begin
                                    score_2 <= score_2 + 4'd1;
                                end
                            end else begin
                                score_1 <= score_1 + 4'd1;
                            end
                        end else begin
                            score_0 <= score_0 + 4'd1;
                        end
                    end

                    // --- Explosión del capacitor (tipo == 1) al contacto en cualquier nivel ---
                    if (hit_obs1 && (obs1_type == 2'd1)) obs1_exploded <= 1'b1;
                    if (hit_obs2 && (obs2_type == 2'd1)) obs2_exploded <= 1'b1;

                    if (hit_obstacle && !god_mode) begin
                        game_over <= 1'b1;
                    end
                end
            end
        end
    end

    // =========================================================================
    // 5. SPRITE ROM DE GALILEO (16x20 de pie / 16x12 agachado, ESCALADO x2)
    // =========================================================================
    wire [9:0] gal_draw_y = is_ducking ? GALILEO_DUCK_Y : galileo_y;
    wire [9:0] gal_draw_h = is_ducking ? 10'd24         : 10'd40;

    wire in_galileo = (hpos >= GALILEO_X) && (hpos < GALILEO_X + 10'd32) &&
                      (vpos >= gal_draw_y) && (vpos < gal_draw_y + gal_draw_h);

    wire [9:0] gal_dx_full = (hpos - GALILEO_X) >> 1;
    wire [9:0] gal_dy_full = (vpos - gal_draw_y) >> 1;
    wire [3:0] gal_dx      = gal_dx_full[3:0];
    wire [4:0] gal_dy_raw  = gal_dy_full[4:0];
    wire [4:0] gal_dy      = (is_ducking && (gal_dy_raw >= 5'd8)) ? (gal_dy_raw + 5'd8) : gal_dy_raw;

    reg [15:0] gal_b1;
    reg [15:0] gal_b0;

    always @(*) begin
        gal_b1 = 16'b0;
        gal_b0 = 16'b0;
        case (gal_dy)
            5'd0:  begin gal_b1 = 16'b0000_0111_1110_0000; gal_b0 = 16'b0000_0000_0000_0000; end
            5'd1:  begin gal_b1 = 16'b0000_1100_0011_0000; gal_b0 = 16'b0000_0011_1100_0000; end
            5'd2:  begin gal_b1 = 16'b0001_1000_0001_1000; gal_b0 = 16'b0000_0111_1110_0000; end
            5'd3:  begin gal_b1 = 16'b0001_0000_0000_1000; gal_b0 = 16'b0000_1111_1111_0000; end
            5'd4:  begin gal_b1 = 16'b0001_0110_0110_1000; gal_b0 = 16'b0000_1001_1001_0000; end
            5'd5:  begin gal_b1 = 16'b0001_0010_0010_1000; gal_b0 = 16'b0000_1111_1111_0000; end
            5'd6:  begin gal_b1 = 16'b0001_1000_0001_1000; gal_b0 = 16'b0000_0111_1110_0000; end
            5'd7:  begin gal_b1 = 16'b0001_1111_1111_1000; gal_b0 = 16'b0000_0000_0000_0000; end
            5'd8:  begin gal_b1 = 16'b0000_1111_1111_0000; gal_b0 = 16'b0000_0000_0000_0000; end
            5'd9:  begin gal_b1 = 16'b0000_0111_1110_0000; gal_b0 = 16'b0000_0000_0000_0000; end
            5'd10: begin gal_b1 = 16'b0001_1111_1111_1000; gal_b0 = 16'b0001_1000_0001_1000; end
            5'd11: begin gal_b1 = 16'b0011_1111_1111_1100; gal_b0 = 16'b0011_1100_0011_1100; end
            5'd12: begin gal_b1 = 16'b0011_1111_1111_1100; gal_b0 = 16'b0011_1111_1111_1100; end
            5'd13: begin gal_b1 = 16'b0011_1111_1111_1100; gal_b0 = 16'b0011_1111_1111_1100; end
            5'd14: begin gal_b1 = 16'b0001_1111_1111_1000; gal_b0 = 16'b0001_1111_1111_1000; end
            5'd15: begin gal_b1 = 16'b0001_1111_1111_1000; gal_b0 = 16'b0001_1111_1111_1000; end
            5'd16: begin gal_b1 = 16'b0001_1111_1111_1000; gal_b0 = 16'b0001_1111_1111_1000; end
            5'd17: begin gal_b1 = 16'b0001_1110_0111_1000; gal_b0 = 16'b0001_1110_0111_1000; end
            5'd18: begin
                if (frame_cnt[3] && on_ground) begin
                    gal_b1 = 16'b0001_1100_0000_1100; gal_b0 = 16'b0001_1100_0000_1100;
                end else begin
                    gal_b1 = 16'b0000_1100_0011_1000; gal_b0 = 16'b0000_1100_0011_1000;
                end
            end
            5'd19: begin
                if (frame_cnt[3] && on_ground) begin
                    gal_b1 = 16'b0011_1000_0000_1110; gal_b0 = 16'b0000_0000_0000_0000;
                end else begin
                    gal_b1 = 16'b0000_1110_0111_0000; gal_b0 = 16'b0000_0000_0000_0000;
                end
            end
            default: begin gal_b1 = 16'b0; gal_b0 = 16'b0; end
        endcase
    end

    wire [1:0] gal_pix = in_galileo ? {gal_b1[15 - gal_dx], gal_b0[15 - gal_dx]} : 2'b00;

    // =========================================================================
    // 6. OBSTÁCULOS: TUERCA, CAPACITOR, BOBINA TESLA, DRON Y PÉNDULO
    // =========================================================================
    wire in_obs1 = (vpos >= obs1_y) && (vpos < obs1_y + obs1_h) &&
                   ({1'b0, hpos} >= obs1_x) && ({1'b0, hpos} < obs1_x + 11'd32);
    wire in_obs2 = (vpos >= obs2_y) && (vpos < obs2_y + obs2_h) &&
                   ({1'b0, hpos} >= obs2_x) && ({1'b0, hpos} < obs2_x + 11'd32);

    wire [9:0] active_obs_x       = in_obs1 ? obs1_x[9:0]   : obs2_x[9:0];
    wire [9:0] active_obs_y       = in_obs1 ? obs1_y        : obs2_y;
    wire [1:0] active_obs_lvl     = in_obs1 ? obs1_lvl      : obs2_lvl;
    wire [1:0] active_obs_type    = in_obs1 ? obs1_type     : obs2_type;
    wire       active_obs_explode = in_obs1 ? obs1_exploded : obs2_exploded;

    wire [9:0] obs_dx_full = (hpos - active_obs_x) >> 1;
    wire [9:0] obs_dy_full = (vpos - active_obs_y) >> 1;
    wire [3:0] obs_dx      = obs_dx_full[3:0];
    wire [4:0] obs_dy_32   = obs_dy_full[4:0]; // 0..15 en 32px, 0..31 en 64px
    wire [3:0] obs_dy      = obs_dy_32[3:0];
    wire [2:0] obs_row     = obs_dy[3] ? ~obs_dy[2:0] : obs_dy[2:0];

    // 6A. Tuerca / Engranaje (Niveles 0, 1 y 2)
    reg [15:0] gear_bits;
    always @(*) begin
        case (obs_row)
            3'd0: gear_bits = 16'b0000_0011_1100_0000;
            3'd1: gear_bits = 16'b0001_0011_1100_1000;
            3'd2: gear_bits = 16'b0011_1111_1111_1100;
            3'd3: gear_bits = 16'b0011_1111_1111_1100;
            3'd4: gear_bits = 16'b0001_1110_0111_1000;
            3'd5: gear_bits = 16'b0111_1100_0011_1110;
            3'd6: gear_bits = 16'b1111_1000_0001_1111;
            3'd7: gear_bits = 16'b1111_1000_0001_1111;
        endcase
    end

    // 6B. Capacitor Electrolítico (Niveles 0, 1 y 2; explota solo al contacto)
    reg [15:0] cap_b1, cap_b0;
    always @(*) begin
        cap_b1 = 16'b0;
        cap_b0 = 16'b0;
        if (active_obs_explode) begin
            case (obs_dy)
                4'd0:  begin cap_b1 = 16'b0001_0010_0100_1000; cap_b0 = 16'b0001_0010_0100_1000; end
                4'd1:  begin cap_b1 = 16'b0000_1111_1111_0000; cap_b0 = 16'b0000_1111_1111_0000; end
                4'd2:  begin cap_b1 = 16'b0011_1111_1111_1100; cap_b0 = 16'b0011_1111_1111_1100; end
                4'd3:  begin cap_b1 = 16'b0111_1111_1111_1110; cap_b0 = 16'b0111_1111_1111_1110; end
                4'd4:  begin cap_b1 = 16'b0011_1111_1111_1100; cap_b0 = 16'b0011_1111_1111_1100; end
                4'd5:  begin cap_b1 = 16'b0001_1111_1111_1000; cap_b0 = 16'b0001_1111_1111_1000; end
                4'd6:  begin cap_b1 = 16'b0010_1111_1111_0100; cap_b0 = 16'b0010_1111_1111_0100; end
                4'd7:  begin cap_b1 = 16'b0001_1011_1101_1000; cap_b0 = 16'b0000_0011_1100_0000; end
                4'd8:  begin cap_b1 = 16'b0000_1111_1100_0000; cap_b0 = 16'b0000_0001_0011_0000; end
                4'd9,
                4'd10,
                4'd11: begin cap_b1 = 16'b0000_1111_1100_0000; cap_b0 = 16'b0000_0000_0011_0000; end
                4'd12: begin cap_b1 = 16'b0000_1111_1111_0000; cap_b0 = 16'b0000_0000_0000_0000; end
                4'd13,
                4'd14,
                4'd15: begin cap_b1 = 16'b0000_0000_0000_0000; cap_b0 = 16'b0000_0110_0110_0000; end
                default: begin cap_b1 = 16'b0; cap_b0 = 16'b0; end
            endcase
        end else begin
            case (obs_dy)
                4'd0: begin
                    if (frame_cnt[3]) begin
                        cap_b1 = 16'b0000_0001_0000_0000; cap_b0 = 16'b0000_0001_0000_0000;
                    end
                end
                4'd1: begin
                    if (!frame_cnt[3]) begin
                        cap_b1 = 16'b0000_0010_1000_0000; cap_b0 = 16'b0000_0010_1000_0000;
                    end
                end
                4'd2:  begin cap_b1 = 16'b0000_0000_0000_0000; cap_b0 = 16'b0000_1111_1111_0000; end
                4'd3,
                4'd4,
                4'd5,
                4'd6,
                4'd7,
                4'd8,
                4'd9,
                4'd10,
                4'd11: begin cap_b1 = 16'b0000_1111_1100_0000; cap_b0 = 16'b0000_0000_0011_0000; end
                4'd12: begin cap_b1 = 16'b0000_1111_1111_0000; cap_b0 = 16'b0000_0000_0000_0000; end
                4'd13,
                4'd14,
                4'd15: begin cap_b1 = 16'b0000_0000_0000_0000; cap_b0 = 16'b0000_0110_0110_0000; end
                default: begin cap_b1 = 16'b0; cap_b0 = 16'b0; end
            endcase
        end
    end

    // 6C. Bobina Tesla (Solo Nivel 0 Bajo)
    reg [15:0] tesla_b1, tesla_b0;
    always @(*) begin
        tesla_b1 = 16'b0;
        tesla_b0 = 16'b0;
        case (obs_dy)
            4'd0: begin
                if (frame_cnt[2]) begin
                    tesla_b1 = 16'b0010_0001_1000_0100; tesla_b0 = 16'b0010_0001_1000_0100;
                end else begin
                    tesla_b1 = 16'b0100_0100_0010_0010; tesla_b0 = 16'b0100_0100_0010_0010;
                end
            end
            4'd1: begin
                if (frame_cnt[2]) begin
                    tesla_b1 = 16'b0001_1000_0001_1000; tesla_b0 = 16'b0001_1000_0001_1000;
                end else begin
                    tesla_b1 = 16'b0010_0100_0010_0100; tesla_b0 = 16'b0010_0100_0010_0100;
                end
            end
            4'd2,
            4'd4:  begin tesla_b1 = 16'b0000_0000_0000_0000; tesla_b0 = 16'b0001_1111_1111_1000; end
            4'd3:  begin tesla_b1 = 16'b0000_0011_1100_0000; tesla_b0 = 16'b0011_1111_1111_1100; end
            4'd5,
            4'd7,
            4'd9,
            4'd11: begin tesla_b1 = 16'b0000_0111_1110_0000; tesla_b0 = 16'b0000_0000_0000_0000; end
            4'd6,
            4'd8,
            4'd10: begin tesla_b1 = 16'b0000_0000_0000_0000; tesla_b0 = 16'b0000_0111_1110_0000; end
            4'd12: begin tesla_b1 = 16'b0000_1111_1111_0000; tesla_b0 = 16'b0000_1111_1111_0000; end
            4'd13: begin tesla_b1 = 16'b0001_1111_1111_1000; tesla_b0 = 16'b0000_0000_0000_0000; end
            4'd14,
            4'd15: begin tesla_b1 = 16'b0011_1111_1111_1100; tesla_b0 = 16'b0000_0000_0000_0000; end
            default: begin tesla_b1 = 16'b0; tesla_b0 = 16'b0; end
        endcase
    end

    // 6D. Dron Cuadricóptero (Niveles 1 Medio y 2 Alto)
    reg [15:0] drone_b1, drone_b0;
    always @(*) begin
        drone_b1 = 16'b0;
        drone_b0 = 16'b0;
        case (obs_dy)
            4'd3: begin
                if (frame_cnt[2]) begin
                    drone_b1 = 16'b0000_0000_0000_0000; drone_b0 = 16'b1111_1100_0011_1111;
                end else begin
                    drone_b1 = 16'b0000_0000_0000_0000; drone_b0 = 16'b0011_0000_0000_1100;
                end
            end
            4'd4:  begin drone_b1 = 16'b0000_0000_0000_0000; drone_b0 = 16'b0001_0000_0000_1000; end
            4'd5:  begin drone_b1 = 16'b0011_1001_1001_1100; drone_b0 = 16'b0000_0000_0000_0000; end
            4'd6:  begin drone_b1 = 16'b0011_1111_1111_1100; drone_b0 = 16'b0000_0000_0000_0000; end
            4'd7:  begin drone_b1 = 16'b0000_1111_1111_0000; drone_b0 = 16'b0000_0001_1000_0000; end
            4'd8:  begin drone_b1 = 16'b0000_0111_1110_0000; drone_b0 = 16'b0000_0000_0000_0000; end
            4'd9:  begin drone_b1 = 16'b0000_0001_1000_0000; drone_b0 = 16'b0000_0001_1000_0000; end
            4'd10: begin drone_b1 = 16'b0000_0000_0000_0000; drone_b0 = 16'b0000_0100_0010_0000; end
            4'd11: begin drone_b1 = 16'b0000_0000_0000_0000; drone_b0 = 16'b0001_1100_0011_1000; end
            default: begin drone_b1 = 16'b0; drone_b0 = 16'b0; end
        endcase
    end

    // 6E. Péndulo de Galileo (Solo Nivel 2 Alto, 64px)
    reg [15:0] pend_bob_bits;
    always @(*) begin
        case (obs_row)
            3'd0: pend_bob_bits = 16'b0000_0011_1100_0000;
            3'd1: pend_bob_bits = 16'b0000_1111_1111_0000;
            3'd2: pend_bob_bits = 16'b0001_1111_1111_1000;
            3'd3: pend_bob_bits = 16'b0011_1111_1111_1100;
            3'd4: pend_bob_bits = 16'b0011_1111_1111_1100;
            3'd5: pend_bob_bits = 16'b0111_1111_1111_1110;
            3'd6: pend_bob_bits = 16'b0111_1111_1111_1110;
            3'd7: pend_bob_bits = 16'b0111_1111_1111_1110;
        endcase
    end

    wire pend_top_bar = (obs_dy_32 < 5'd2) && (obs_dx >= 4'd3) && (obs_dx <= 4'd12);
    wire pend_rod     = (obs_dy_32 >= 5'd2) && (obs_dy_32 < 5'd16) &&
                        ((obs_dx == 4'd7) || (obs_dx == 4'd8));
    wire pend_bob     = (obs_dy_32 >= 5'd16) && pend_bob_bits[15 - obs_dx];

    // Reglas de aparición por nivel:
    // - Tuercas (tipo 0/3) y Capacitor (tipo 1): Niveles 0, 1 y 2
    // - Dron (tipo 2): Niveles 1 (Medio) y 2 (Alto)
    // - Bobina Tesla (tipo 2): Solo Nivel 0 (Bajo)
    // - Péndulo (tipo 3): Solo Nivel 2 (Alto)
    wire is_in_obs    = in_obs1 || in_obs2;
    wire is_pendulum  = is_in_obs && (active_obs_lvl == 2'd2) && (active_obs_type == 2'd3);
    wire is_drone     = is_in_obs && ((active_obs_lvl == 2'd1) || (active_obs_lvl == 2'd2)) &&
                                     (active_obs_type == 2'd2);
    wire is_tesla     = is_in_obs && (active_obs_lvl == 2'd0) && (active_obs_type == 2'd2);
    wire is_capacitor = is_in_obs && (active_obs_type == 2'd1);
    wire is_gear      = is_in_obs && !is_pendulum && !is_drone && !is_tesla && !is_capacitor;

    wire       pend_pix  = is_pendulum && (pend_top_bar || pend_rod || pend_bob);
    wire [1:0] drone_pix = is_drone     ? {drone_b1[15 - obs_dx], drone_b0[15 - obs_dx]} : 2'b00;
    wire [1:0] tesla_pix = is_tesla     ? {tesla_b1[15 - obs_dx], tesla_b0[15 - obs_dx]} : 2'b00;
    wire [1:0] cap_pix   = is_capacitor ? {cap_b1[15 - obs_dx],   cap_b0[15 - obs_dx]}   : 2'b00;
    wire       gear_pix  = is_gear      && gear_bits[15 - obs_dx];

    // =========================================================================
    // 7. HUD / PUNTAJE (4 dígitos, fuente 3x5 escalada x4)
    // =========================================================================
    localparam [9:0] SCORE_X = 10'd560;
    localparam [9:0] SCORE_Y = 10'd20;

    wire in_score = (hpos >= SCORE_X) && (hpos < SCORE_X + 10'd64) &&
                    (vpos >= SCORE_Y) && (vpos < SCORE_Y + 10'd20);

    wire [9:0] sc_rel_x  = hpos - SCORE_X;
    wire [9:0] sc_rel_y  = vpos - SCORE_Y;
    wire [1:0] digit_idx = sc_rel_x[5:4];
    wire [1:0] font_x    = sc_rel_x[3:2];
    wire [2:0] font_y    = sc_rel_y[4:2];

    reg [3:0] cur_digit;
    always @(*) begin
        case (digit_idx)
            2'd0: cur_digit = score_3;
            2'd1: cur_digit = score_2;
            2'd2: cur_digit = score_1;
            2'd3: cur_digit = score_0;
        endcase
    end

    reg [14:0] font_bitmap;
    always @(*) begin
        case (cur_digit)
            4'd0: font_bitmap = 15'b111_101_101_101_111;
            4'd1: font_bitmap = 15'b010_110_010_010_111;
            4'd2: font_bitmap = 15'b111_001_111_100_111;
            4'd3: font_bitmap = 15'b111_001_111_001_111;
            4'd4: font_bitmap = 15'b101_101_111_001_001;
            4'd5: font_bitmap = 15'b111_100_111_001_111;
            4'd6: font_bitmap = 15'b111_100_111_101_111;
            4'd7: font_bitmap = 15'b111_001_001_001_001;
            4'd8: font_bitmap = 15'b111_101_111_101_111;
            4'd9: font_bitmap = 15'b111_101_111_001_111;
            default: font_bitmap = 15'b0;
        endcase
    end

    wire [3:0] font_bit_idx = (font_y == 3'd0) ? (4'd14 - {2'b00, font_x}) :
                              (font_y == 3'd1) ? (4'd11 - {2'b00, font_x}) :
                              (font_y == 3'd2) ? (4'd8  - {2'b00, font_x}) :
                              (font_y == 3'd3) ? (4'd5  - {2'b00, font_x}) :
                                                 (4'd2  - {2'b00, font_x});

    wire score_pix = in_score && (font_x < 2'd3) && font_bitmap[font_bit_idx];

    // =========================================================================
    // 7B. RÓTULOS "GAME OVER" Y "PAUSA" (Fuente 3x5 escalada x8)
    // =========================================================================
    wire go_box    = game_over && (hpos >= 10'd164) && (hpos < 10'd476) &&
                                  (vpos >= 10'd128) && (vpos < 10'd192);
    wire go_border = go_box && (hpos < 10'd168 || hpos >= 10'd472 ||
                                vpos < 10'd132 || vpos >= 10'd188);

    wire in_go_text   = game_over && (hpos >= 10'd180) && (hpos < 10'd460) &&
                                     (vpos >= 10'd140) && (vpos < 10'd180);
    wire [9:0] go_rel_x = hpos - 10'd180;
    wire [9:0] go_rel_y = vpos - 10'd140;
    wire [3:0] go_char  = go_rel_x[8:5]; // 0..8 -> G, A, M, E, ' ', O, V, E, R
    wire [1:0] go_fx    = go_rel_x[4:3];
    wire [2:0] go_fy    = go_rel_y[5:3];

    reg [14:0] go_bitmap;
    always @(*) begin
        case (go_char)
            4'd0: go_bitmap = 15'b111_100_101_101_111; // G
            4'd1: go_bitmap = 15'b010_101_111_101_101; // A
            4'd2: go_bitmap = 15'b101_111_111_101_101; // M
            4'd3: go_bitmap = 15'b111_100_110_100_111; // E
            4'd5: go_bitmap = 15'b111_101_101_101_111; // O
            4'd6: go_bitmap = 15'b101_101_101_101_010; // V
            4'd7: go_bitmap = 15'b111_100_110_100_111; // E
            4'd8: go_bitmap = 15'b110_101_110_101_101; // R
            default: go_bitmap = 15'b0;                // Espacio (4'd4)
        endcase
    end

    wire [3:0] go_bit_idx = (go_fy == 3'd0) ? (4'd14 - {2'b00, go_fx}) :
                            (go_fy == 3'd1) ? (4'd11 - {2'b00, go_fx}) :
                            (go_fy == 3'd2) ? (4'd8  - {2'b00, go_fx}) :
                            (go_fy == 3'd3) ? (4'd5  - {2'b00, go_fx}) :
                                              (4'd2  - {2'b00, go_fx});

    wire go_text_pix = in_go_text && (go_fx < 2'd3) && go_bitmap[go_bit_idx];

    // Cartel "PAUSA" (cuando paused && !game_over)
    wire pz_box    = (paused && !game_over) && (hpos >= 10'd228) && (hpos < 10'd412) &&
                                               (vpos >= 10'd128) && (vpos < 10'd192);
    wire pz_border = pz_box && (hpos < 10'd232 || hpos >= 10'd408 ||
                                vpos < 10'd132 || vpos >= 10'd188);

    wire in_pz_text   = (paused && !game_over) && (hpos >= 10'd244) && (hpos < 10'd396) &&
                                                  (vpos >= 10'd140) && (vpos < 10'd180);
    wire [9:0] pz_rel_x = hpos - 10'd244;
    wire [9:0] pz_rel_y = vpos - 10'd140;
    wire [2:0] pz_char  = pz_rel_x[7:5]; // 0..4 -> P, A, U, S, A
    wire [1:0] pz_fx    = pz_rel_x[4:3];
    wire [2:0] pz_fy    = pz_rel_y[5:3];

    reg [14:0] pz_bitmap;
    always @(*) begin
        case (pz_char)
            3'd0: pz_bitmap = 15'b111_101_111_100_100; // P
            3'd1: pz_bitmap = 15'b010_101_111_101_101; // A
            3'd2: pz_bitmap = 15'b101_101_101_101_111; // U
            3'd3: pz_bitmap = 15'b111_100_111_001_111; // S
            3'd4: pz_bitmap = 15'b111_100_110_100_111; // E
            default: pz_bitmap = 15'b0;
        endcase
    end

    wire [3:0] pz_bit_idx = (pz_fy == 3'd0) ? (4'd14 - {2'b00, pz_fx}) :
                            (pz_fy == 3'd1) ? (4'd11 - {2'b00, pz_fx}) :
                            (pz_fy == 3'd2) ? (4'd8  - {2'b00, pz_fx}) :
                            (pz_fy == 3'd3) ? (4'd5  - {2'b00, pz_fx}) :
                                              (4'd2  - {2'b00, pz_fx});

    wire pz_text_pix = in_pz_text && (pz_fx < 2'd3) && pz_bitmap[pz_bit_idx];

    // =========================================================================
    // 8. FONDO PIXEL ART: QUETZAL + ARCO + EDIFICIO GALILEO + BANDERA + TIKAL
    // =========================================================================
    wire cloud_1 = ((hpos >= 10'd42  && hpos < 10'd110 && vpos >= 10'd54  && vpos < 10'd70) ||
                    (hpos >= 10'd58  && hpos < 10'd94  && vpos >= 10'd42  && vpos < 10'd54));
    wire cloud_2 = ((hpos >= 10'd254 && hpos < 10'd334 && vpos >= 10'd40  && vpos < 10'd58) ||
                    (hpos >= 10'd274 && hpos < 10'd314 && vpos >= 10'd28  && vpos < 10'd40));
    wire cloud_3 = ((hpos >= 10'd438 && hpos < 10'd506 && vpos >= 10'd66  && vpos < 10'd82) ||
                    (hpos >= 10'd454 && hpos < 10'd490 && vpos >= 10'd54  && vpos < 10'd66));
    wire volcano_smoke = ((hpos >= 10'd522 && hpos < 10'd538 && vpos >= 10'd176 && vpos < 10'd190) ||
                          (hpos >= 10'd534 && hpos < 10'd560 && vpos >= 10'd162 && vpos < 10'd178));

    // Quetzal volando en el cielo (16x10 escalado x3 = 48x30 px, con aleteo)
    localparam [9:0] QUETZAL_X = 10'd156;
    localparam [9:0] QUETZAL_Y = 10'd104;
    wire in_quetzal = (hpos >= QUETZAL_X) && (hpos < QUETZAL_X + 10'd48) &&
                      (vpos >= QUETZAL_Y) && (vpos < QUETZAL_Y + 10'd30);
    wire [5:0] q_x6 = hpos[5:0] - QUETZAL_X[5:0];
    wire [4:0] q_y5 = vpos[4:0] - QUETZAL_Y[4:0];
    wire [3:0] q_dx = (q_x6 < 6'd3)  ? 4'd0  : (q_x6 < 6'd6)  ? 4'd1  :
                      (q_x6 < 6'd9)  ? 4'd2  : (q_x6 < 6'd12) ? 4'd3  :
                      (q_x6 < 6'd15) ? 4'd4  : (q_x6 < 6'd18) ? 4'd5  :
                      (q_x6 < 6'd21) ? 4'd6  : (q_x6 < 6'd24) ? 4'd7  :
                      (q_x6 < 6'd27) ? 4'd8  : (q_x6 < 6'd30) ? 4'd9  :
                      (q_x6 < 6'd33) ? 4'd10 : (q_x6 < 6'd36) ? 4'd11 :
                      (q_x6 < 6'd39) ? 4'd12 : (q_x6 < 6'd42) ? 4'd13 :
                      (q_x6 < 6'd45) ? 4'd14 : 4'd15;
    wire [3:0] q_dy = (q_y5 < 5'd3)  ? 4'd0 : (q_y5 < 5'd6)  ? 4'd1 :
                      (q_y5 < 5'd9)  ? 4'd2 : (q_y5 < 5'd12) ? 4'd3 :
                      (q_y5 < 5'd15) ? 4'd4 : (q_y5 < 5'd18) ? 4'd5 :
                      (q_y5 < 5'd21) ? 4'd6 : (q_y5 < 5'd24) ? 4'd7 :
                      (q_y5 < 5'd27) ? 4'd8 : 4'd9;
    reg [15:0] q_b1, q_b0;
    always @(*) begin
        q_b1 = 16'b0;
        q_b0 = 16'b0;
        case (q_dy)
            4'd0: begin
                if (frame_cnt[4]) begin
                    q_b1 = 16'b0000_0000_0000_0000; q_b0 = 16'b0000_0011_0000_0000;
                end else begin
                    q_b1 = 16'b0000_0000_0000_0000; q_b0 = 16'b0000_0000_0000_0000;
                end
            end
            4'd1: begin
                if (frame_cnt[4]) begin
                    q_b1 = 16'b0000_0000_0001_0000; q_b0 = 16'b0000_0111_1001_0000;
                end else begin
                    q_b1 = 16'b0000_0000_0001_0000; q_b0 = 16'b0000_0000_0001_0000;
                end
            end
            4'd2: begin
                q_b1 = 16'b0000_0000_0000_0100; q_b0 = 16'b0000_0011_1111_1100;
            end
            4'd3: begin
                q_b1 = 16'b0000_0000_0000_0110; q_b0 = 16'b0000_0001_1111_1110;
            end
            4'd4: begin
                q_b1 = 16'b0000_0000_0111_0000; q_b0 = 16'b0000_0011_1000_1000;
            end
            4'd5: begin
                if (!frame_cnt[4]) begin
                    q_b1 = 16'b0000_0000_0111_0000; q_b0 = 16'b0001_1111_1000_0000;
                end else begin
                    q_b1 = 16'b0000_0000_0111_0000; q_b0 = 16'b0001_1100_0000_0000;
                end
            end
            4'd6: begin
                q_b1 = 16'b0000_0000_0000_0000; q_b0 = 16'b0011_1000_0000_0000;
            end
            4'd7: begin
                q_b1 = 16'b0000_0000_0000_0000; q_b0 = 16'b0110_0000_0000_0000;
            end
            4'd8: begin
                q_b1 = 16'b0000_0000_0000_0000; q_b0 = 16'b1100_0000_0000_0000;
            end
            4'd9: begin
                q_b1 = 16'b0000_0000_0000_0000; q_b0 = 16'b1000_0000_0000_0000;
            end
            default: begin q_b1 = 16'b0; q_b0 = 16'b0; end
        endcase
    end
    wire [1:0] quetzal_pix = in_quetzal ? {q_b1[15 - q_dx], q_b0[15 - q_dx]} : 2'b00;

    // Volcanes de Guatemala (Agua a la izquierda, Fuego a la derecha)
    wire volcano_1 = (vpos >= 10'd180) && (vpos < GROUND_Y) &&
                     ({1'b0, hpos} + {1'b0, vpos} >= 11'd290) &&
                     ({1'b0, hpos} + 11'd70 <= {1'b0, vpos});
    wire volcano_2 = (vpos >= 10'd190) && (vpos < GROUND_Y) &&
                     ({1'b0, hpos} + {1'b0, vpos} >= 11'd720) &&
                     ({1'b0, hpos} <= {1'b0, vpos} + 11'd340);

    // Arco de Santa Catalina (izquierda)
    wire arch_hole   = (hpos >= 10'd62  && hpos < 10'd94  && vpos >= 10'd362 && vpos < GROUND_Y) ||
                       (hpos >= 10'd66  && hpos < 10'd90  && vpos >= 10'd352 && vpos < 10'd362);
    wire arch_body   = (hpos >= 10'd40  && hpos < 10'd116 && vpos >= 10'd304 && vpos < GROUND_Y) && !arch_hole;
    wire arch_turret = (hpos >= 10'd62  && hpos < 10'd94  && vpos >= 10'd276 && vpos < 10'd304);
    wire arch_roof   = (hpos >= 10'd66  && hpos < 10'd90  && vpos >= 10'd268 && vpos < 10'd276);
    wire arch_clock  = (hpos >= 10'd72  && hpos < 10'd84  && vpos >= 10'd284 && vpos < 10'd296);
    wire arch_trim   = ((hpos >= 10'd40 && hpos < 10'd116 && vpos >= 10'd304 && vpos < 10'd308) ||
                        (hpos >= 10'd44 && hpos < 10'd48  && vpos >= 10'd308 && vpos < GROUND_Y) ||
                        (hpos >= 10'd108 && hpos < 10'd112 && vpos >= 10'd308 && vpos < GROUND_Y));

    // Edificio Universidad Galileo (centro, fachada café/beige con rótulo GALILEO)
    wire in_building = (hpos >= 10'd184 && hpos < 10'd436 && vpos >= 10'd244 && vpos < GROUND_Y);
    wire bldg_roof   = (hpos >= 10'd180 && hpos < 10'd440 && vpos >= 10'd244 && vpos < 10'd254);
    wire bldg_stripe = in_building &&
                       ((vpos >= 10'd294 && vpos < 10'd302) ||
                        (vpos >= 10'd326 && vpos < 10'd334) ||
                        (vpos >= 10'd358 && vpos < 10'd366));
    wire bldg_door   = (hpos >= 10'd294 && hpos < 10'd326 && vpos >= 10'd392 && vpos < GROUND_Y);

    // Rótulo "GALILEO" en colores de la universidad (fondo azul, borde dorado, letras blancas)
    wire bldg_sign_box    = (hpos >= 10'd246 && hpos < 10'd374 && vpos >= 10'd256 && vpos < 10'd288);
    wire bldg_sign_border = bldg_sign_box &&
                            (hpos < 10'd248 || hpos >= 10'd372 || vpos < 10'd258 || vpos >= 10'd286);

    wire in_sign_text = (hpos >= 10'd256) && (hpos < 10'd368) &&
                        (vpos >= 10'd262) && (vpos < 10'd282);
    wire [9:0] sg_rel_x  = hpos - 10'd256;
    wire [9:0] sg_rel_y  = vpos - 10'd262;
    wire [2:0] sg_char   = sg_rel_x[6:4]; // 0..6 -> G, A, L, I, L, E, O
    wire [1:0] sg_fx     = sg_rel_x[3:2]; // 0..3
    wire [2:0] sg_fy     = sg_rel_y[4:2]; // 0..4

    reg [14:0] sg_bitmap;
    always @(*) begin
        case (sg_char)
            3'd0: sg_bitmap = 15'b111_100_101_101_111; // G
            3'd1: sg_bitmap = 15'b010_101_111_101_101; // A
            3'd2: sg_bitmap = 15'b100_100_100_100_111; // L
            3'd3: sg_bitmap = 15'b111_010_010_010_111; // I
            3'd4: sg_bitmap = 15'b100_100_100_100_111; // L
            3'd5: sg_bitmap = 15'b111_100_110_100_111; // E
            3'd6: sg_bitmap = 15'b111_101_101_101_111; // O
            default: sg_bitmap = 15'b0;
        endcase
    end

    wire [3:0] sg_bit_idx = (sg_fy == 3'd0) ? (4'd14 - {2'b00, sg_fx}) :
                            (sg_fy == 3'd1) ? (4'd11 - {2'b00, sg_fx}) :
                            (sg_fy == 3'd2) ? (4'd8  - {2'b00, sg_fx}) :
                            (sg_fy == 3'd3) ? (4'd5  - {2'b00, sg_fx}) :
                                              (4'd2  - {2'b00, sg_fx});

    wire sign_text_pix = in_sign_text && (sg_fx < 2'd3) && sg_bitmap[sg_bit_idx];

    wire bldg_window = in_building && !bldg_roof && !bldg_stripe && !bldg_door && !bldg_sign_box &&
                       (hpos >= 10'd196 && hpos < 10'd424) &&
                       ((vpos >= 10'd262 && vpos < 10'd290) ||
                        (vpos >= 10'd304 && vpos < 10'd324) ||
                        (vpos >= 10'd336 && vpos < 10'd356) ||
                        (vpos >= 10'd368 && vpos < 10'd382)) &&
                       (hpos[4:2] != 3'b000);

    // Bandera de Guatemala (derecha del edificio)
    wire flag_pole  = (hpos >= 10'd456 && hpos < 10'd460 && vpos >= 10'd312 && vpos < GROUND_Y);
    wire in_flag    = (hpos >= 10'd460 && hpos < 10'd508 && vpos >= 10'd316 && vpos < 10'd346);
    wire flag_white = in_flag && (hpos >= 10'd476 && hpos < 10'd492);
    wire flag_crest = in_flag && (hpos >= 10'd481 && hpos < 10'd487 && vpos >= 10'd328 && vpos < 10'd334);

    // Templo I de Tikal (Gran Jaguar, a la derecha)
    wire tikal_body = ((hpos >= 10'd530 && hpos < 10'd626 && vpos >= 10'd396 && vpos < GROUND_Y) ||
                       (hpos >= 10'd538 && hpos < 10'd618 && vpos >= 10'd374 && vpos < 10'd396) ||
                       (hpos >= 10'd546 && hpos < 10'd610 && vpos >= 10'd354 && vpos < 10'd374) ||
                       (hpos >= 10'd554 && hpos < 10'd602 && vpos >= 10'd336 && vpos < 10'd354) ||
                       (hpos >= 10'd562 && hpos < 10'd594 && vpos >= 10'd318 && vpos < 10'd336) ||
                       (hpos >= 10'd568 && hpos < 10'd588 && vpos >= 10'd304 && vpos < 10'd318));
    wire tikal_stairs = (hpos >= 10'd570 && hpos < 10'd586 && vpos >= 10'd336 && vpos < GROUND_Y);
    wire tikal_door   = (hpos >= 10'd574 && hpos < 10'd582 && vpos >= 10'd324 && vpos < 10'd336);
    wire tikal_step_line = tikal_stairs && (vpos[2:0] == 3'd0);

    // Árbol del campus (izquierda del edificio)
    wire tree_l_trunk = (hpos >= 10'd146 && hpos < 10'd154 && vpos >= 10'd392 && vpos < GROUND_Y);
    wire tree_l_leaf  = ((hpos >= 10'd132 && hpos < 10'd168 && vpos >= 10'd368 && vpos < 10'd392) ||
                         (hpos >= 10'd140 && hpos < 10'd160 && vpos >= 10'd354 && vpos < 10'd368));

    wire [4:0] ground_scroll = hpos[4:0] + scroll_x;
    wire stone_mortar = (vpos[3:0] == 4'd0) || (ground_scroll == 5'd0);

    // =========================================================================
    // 9. COMPOSICIÓN FINAL DE COLORES (Prioridad de capas)
    // =========================================================================
    reg [5:0] pixel_color;

    always @(*) begin
        if (!display_on) begin
            pixel_color = COL_BLACK;
        end else if (score_pix) begin
            pixel_color = COL_WHITE;
        end else if (go_text_pix) begin
            pixel_color = COL_WHITE;
        end else if (go_border) begin
            pixel_color = COL_GOLD;
        end else if (go_box) begin
            pixel_color = COL_BLACK;
        end else if (pz_text_pix) begin
            pixel_color = COL_WHITE;
        end else if (pz_border) begin
            pixel_color = COL_GOLD;
        end else if (pz_box) begin
            pixel_color = COL_ROBE;
        end else if (gal_pix != 2'b00) begin
            case (gal_pix)
                2'b01:   pixel_color = COL_SKIN;
                2'b10:   pixel_color = (gal_dy == 5'd19) ? COL_WOOD :
                                       (gal_dy < 5'd6)   ? COL_GRAY_LIGHT : COL_WHITE;
                2'b11:   pixel_color = COL_ROBE;
                default: pixel_color = COL_SKY;
            endcase
        end else if (pend_pix) begin
            if (pend_top_bar) begin
                pixel_color = COL_WOOD;
            end else if (pend_rod) begin
                pixel_color = COL_GRAY_LIGHT;
            end else begin
                pixel_color = (obs_dx[0] ^ obs_dy[0]) ? COL_GOLD : COL_BRONZE;
            end
        end else if (drone_pix != 2'b00) begin
            case (drone_pix)
                2'b01:   pixel_color = COL_GRAY_LIGHT;
                2'b10:   pixel_color = (obs_dy == 4'd5) ? COL_GRAY_DARK : COL_ROBE;
                2'b11:   pixel_color = frame_cnt[3] ? COL_RED : COL_GOLD;
                default: pixel_color = COL_SKY;
            endcase
        end else if (tesla_pix != 2'b00) begin
            case (tesla_pix)
                2'b01:   pixel_color = COL_GRAY_LIGHT;
                2'b10:   pixel_color = (obs_dy >= 4'd13) ? COL_GRAY_DARK : COL_BRONZE;
                2'b11:   pixel_color = (obs_dx[0] ^ obs_dy[0] ^ frame_cnt[2]) ? COL_WHITE : COL_GOLD;
                default: pixel_color = COL_SKY;
            endcase
        end else if (cap_pix != 2'b00) begin
            case (cap_pix)
                2'b01:   pixel_color = COL_GRAY_LIGHT;
                2'b10:   pixel_color = COL_GRAY_DARK;
                2'b11:   pixel_color = (active_obs_explode && obs_dy >= 4'd2 && obs_dy <= 4'd4 &&
                                        obs_dx >= 4'd6 && obs_dx <= 4'd9) ? COL_WHITE :
                                       (obs_dx[0] ^ obs_dy[0] ^ frame_cnt[2]) ? COL_GOLD : COL_RED;
                default: pixel_color = COL_SKY;
            endcase
        end else if (gear_pix) begin
            if (active_obs_lvl == 2'd2) begin
                pixel_color = (obs_dx[0] ^ obs_dy[0]) ? COL_RED : COL_GRAY_DARK;
            end else if (active_obs_lvl == 2'd1) begin
                pixel_color = (obs_dx[0] ^ obs_dy[0]) ? COL_GOLD : COL_GRAY_DARK;
            end else begin
                pixel_color = (obs_dx[0] ^ obs_dy[0]) ? COL_GRAY_LIGHT : COL_GRAY_DARK;
            end
        end else if (vpos >= GROUND_Y) begin
            if (vpos < GROUND_Y + 10'd12) begin
                pixel_color = COL_GRASS;
            end else begin
                pixel_color = stone_mortar ? COL_GRAY_LIGHT : COL_GRAY_DARK;
            end
        end else if (quetzal_pix != 2'b00) begin
            case (quetzal_pix)
                2'b01:   pixel_color = COL_GRASS;
                2'b10:   pixel_color = COL_RED;
                2'b11:   pixel_color = COL_GOLD;
                default: pixel_color = COL_SKY;
            endcase
        end else if (tree_l_leaf) begin
            pixel_color = COL_PINE;
        end else if (tree_l_trunk) begin
            pixel_color = COL_WOOD;
        end else if (tikal_door) begin
            pixel_color = COL_BLACK;
        end else if (tikal_step_line) begin
            pixel_color = COL_GRAY_LIGHT;
        end else if (tikal_stairs) begin
            pixel_color = COL_GRAY_DARK;
        end else if (tikal_body) begin
            pixel_color = COL_GRAY_LIGHT;
        end else if (flag_crest) begin
            pixel_color = COL_GOLD;
        end else if (flag_white) begin
            pixel_color = COL_WHITE;
        end else if (in_flag) begin
            pixel_color = COL_WINDOW;
        end else if (flag_pole) begin
            pixel_color = COL_GRAY_DARK;
        end else if (arch_clock || arch_trim) begin
            pixel_color = COL_WHITE;
        end else if (arch_roof) begin
            pixel_color = COL_BRONZE;
        end else if (arch_body || arch_turret) begin
            pixel_color = COL_GOLD;
        end else if (sign_text_pix) begin
            pixel_color = COL_WHITE;
        end else if (bldg_sign_border) begin
            pixel_color = COL_GOLD;
        end else if (bldg_sign_box) begin
            pixel_color = COL_ROBE;
        end else if (bldg_roof) begin
            pixel_color = COL_WOOD;
        end else if (bldg_stripe) begin
            pixel_color = COL_SKIN;
        end else if (bldg_door || bldg_window) begin
            pixel_color = COL_GRAY_DARK;
        end else if (in_building) begin
            pixel_color = COL_BRONZE;
        end else if (volcano_1 || volcano_2) begin
            pixel_color = COL_VOLCANO;
        end else if (cloud_1 || cloud_2 || cloud_3 || volcano_smoke) begin
            pixel_color = COL_WHITE;
        end else begin
            pixel_color = game_over ? COL_SKY_OVER : COL_SKY;
        end
    end

    always @(posedge clk) begin
    if (!rst_n) begin
        R       <= 2'b00;
        G       <= 2'b00;
        B       <= 2'b00;
        hsync_d <= 1'b1;
        vsync_d <= 1'b1;
    end else begin
        R       <= pixel_color[5:4];
        G       <= pixel_color[3:2];
        B       <= pixel_color[1:0];
        hsync_d <= hsync;
        vsync_d <= vsync;
    end
end
endmodule
