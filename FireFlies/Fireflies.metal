#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float pointSize [[point_size]];
    float3 color;
    float alpha;
};

float VectorNoise(float3 position) {
    const float3 NOISE_DOT_STRENGTH = float3(12.9898, 78.233, 45.164);
    const float  NOISE_SCALER       = 43758.5453;
    
    // --- Dimensional Compression ---
    // Takes a 3D position (x, y, z) and projects it onto a "Magic Vector."
    // This combines three unique inputs into one single scalar value.
    
    // NOISE_DOT_STRENGTH: A set of prime-like constants that ensure
    //                     small changes in position create large changes in output.
    float dotProduct = dot(position, NOISE_DOT_STRENGTH);
    
    // --- Chaos Generation ---
    // 1. sin(dotProduct): Creates a value that oscillates between -1.0 and 1.0.
    // 2. NOISE_SCALER:    A massive multiplier (43758.5453) that "stretches"
    //                     the sine wave until it overlaps itself millions of times.
    float sineWave = sin(dotProduct) * NOISE_SCALER;
    
    // --- Result Normalization ---
    // fract() strips away the whole number and keeps only the decimals.
    
    // Example: If sineWave is 43758.5453, fract returns 0.5453.
    // This ensures our "random" result is always between 0.0 and 1.0.
    return fract(sineWave);
}

vertex VertexOut fireflyVertex(uint vid [[vertex_id]],
                               constant float &time [[buffer(0)]],
                               constant float2 &viewport [[buffer(1)]],
                               constant float3 &uniforms [[buffer(2)]]) {
    VertexOut out;
    float id = float(vid);
    
    // --- MAGIC SEED CONSTANTS ---
    // These act like coordinates in a giant field of random numbers.
    // Changing these "re-rolls" the DNA for all fireflies.

    // Seeds for the initial distance from the center (Radius)
    const float SEED_R_X = 789.012;
    const float SEED_R_Y = 3.3;

    // Seeds for the individual movement speed of each dot
    const float SEED_SPD_X = 11.11;
    const float SEED_SPD_Y = 22.22;

    // Seeds for the 'wobble' or oscillation patterns
    const float SEED_WOB_X = 33.33;
    const float SEED_WOB_Y = 44.44;

    // Seeds for the Latitude (Vertical angle on the sphere)
    const float SEED_LAT_X = 456.789;
    const float SEED_LAT_Y = 0.2;

    // Seeds for the Longitude (Horizontal angle on the sphere)
    const float SEED_LON_X = 123.456;
    const float SEED_LON_Y = 1.1;

    // --- INSIDE THE SHADER ---
    // We combine the unique Particle ID with our seeds to create
    // a "Unique Fingerprint" for every single dot on the screen.
    const float3 SEED_RADIUS = float3(id, SEED_R_X,   SEED_R_Y);
    const float3 SEED_SPEED  = float3(id, SEED_SPD_X, SEED_SPD_Y);
    const float3 SEED_WOBBLE = float3(id, SEED_WOB_X, SEED_WOB_Y);
    const float3 SEED_LAT    = float3(id, SEED_LAT_X, SEED_LAT_Y);
    const float3 SEED_LON    = float3(id, SEED_LON_X, SEED_LON_Y);

    // Geometry Constants
    // Used to calculate angles so the dots can be distributed in a perfect circle or sphere.
    const float PI_TWO       = 2 * M_PI_F;
    // Determines if dots cluster in the center or spread out toward the edges.
    const float RADIUS_POW   = 0.5;
    // Adds life to the animation; without it, the dots would stay perfectly flat or still.
    const float WOBBLE_AMP   = 0.05;
    // Ensures the sphere fits perfectly within the user's screen or window size.
    const float FILL_SCALE   = 1.0;
    /*
     +----------------+------------+------------+------------+----------------------------+
     | PRESET STYLE   | RADIUS_POW | WOBBLE_AMP | FILL_SCALE | VISUAL RESULT              |
     +----------------+------------+------------+------------+----------------------------+
     | Solid Sphere   |    0.5     |    0.05    |    1.0     | Uniform, steady ball.      |
     +----------------+------------+------------+------------+----------------------------+
     | Hollow Bubble  |    0.3     |    0.05    |    1.0     | Dots stick to the surface. |
     +----------------+------------+------------+------------+----------------------------+
     | Galactic Core  |    3.0     |    0.10    |    1.2     | Dense center, loose edges. |
     +----------------+------------+------------+------------+----------------------------+
     | Static Ring    |    0.5     |    0.00    |    1.0     | Still, wide-spread ring.   |
     +----------------+------------+------------+------------+----------------------------+
     */
    
    // --- GEOMETRY MAPPING CONSTANTS ---
    /*
                    NORMALIZED_TO_SIGNED_SCALE
    
     The value 2.0 originates from the definition that the diameter of any circle or sphere is always twice the length of its radius (d = 2r).
     */
    const float NORMALIZED_TO_SIGNED_SCALE  = 2.0;  // Scales [0...1] to [0...2]
    const float SIGNED_RANGE_CENTER         = 1.0;  // Shifts [0...2] to [-1...1]
    /*
     latitude:  0.0       0.25      0.5       0.75      1.0
                 |---------|---------|---------|---------|
                 |         |         |         |         |       +Z  (top pole, sphereZ = +1)
     Step 1: scale by 2.0 (NORMALIZED_TO_SIGNED_SCALE)   |        ●
     sphereZ:    0 ------ 0.5 ------ 1 ------ 1.5 ------ 2       /|\
                 (wrong center, off-origin)    |         |      / | \
                 |         |         |         |         |     ●--+--●  ← equator (sphereZ = 0)
     Step 2: shift by -1 (SIGNED_RANGE_CENTER) |         |      \ | /
     sphereZ:   -1 ------ 0.5 ------ 0 ----- +0.5 ----- +1       \|/
                 (now centered, full Z range)  |         |        ●  (bottom pole, sphereZ = -1)
                 |         |         |         |         |       -Z
     X/Y radius: 0 ------ 0.866 ---- 1 ------ 0.866 ---- 0
    
     (r = sqrt(1 - z^2))

    */
    const float SPHERE_RADIUS = 1.0;  // The base sphere radius before scaling
    const float SQRT_SAFE_MIN = 0.0;  // Prevents square root of negative numbers
    /*
                SQRT_SAFE_MIN
     
     If numerical "rXY" error pushes me slightly outside the sphere, snap me back to the surface.
     
     What happens if you don’t clamp "sqrt(max(SQRT_SAFE_MIN, SPHERE_RADIUS - z * z))"
     On GPUs this produces:
        - NaN
        which spreads to:
            - normals
            - lighting
            - fog
            - color
            - entire pixel

     !! One NaN can corrupt the whole fragment. !!
     
     What SQRT_SAFE_MIN actually guarantees
        - ✔ sqrt() never receives a negative value
        - ✔ no NaN values
        - ✔ stable pixels and lighting
     */
    
    // --- MOTION VARIATION CONSTANTS ---
    const float DOT_MIN_SPEED = 0.50;       // How far speeds can deviate above the minimum.
    const float DOT_SPEED_VARIANCE  = 0.50; // No dot is ever allowed to move slower than this.
    /*
                                        MOTION SPEED CONFIGURATIONS
     +-----------------------+------------+-------------------+----------------------------------------------+
     | EFFECT NAME           | MIN_SPEED  | SPEED_VARIANCE    | VISUAL RESULT                                |
     |                       | (Base)     | (Random)          |                                              |
     +-----------------------+------------+-------------------+----------------------------------------------+
     | Frozen Drift          |   0.05     |      0.05         | Barely moving; almost static ambience        |
     +-----------------------+------------+-------------------+----------------------------------------------+
     | Calm Ambient          |   0.20     |      0.10         | Slow motion with subtle variation            |
     +-----------------------+------------+-------------------+----------------------------------------------+
     | Balanced Natural      |   0.50     |      0.50         | Organic motion; no dead dots                 |
     +-----------------------+------------+-------------------+----------------------------------------------+
     | Mechanical Flow       |   0.80     |      0.00         | Uniform speed; clean, artificial look        |
     +-----------------------+------------+-------------------+----------------------------------------------+
     | Energetic Swarm       |   0.60     |      1.20         | Fast swarm with varied motion                |
     +-----------------------+------------+-------------------+----------------------------------------------+
     | Chaotic Fireflies     |   0.20     |      1.50         | Extreme contrast: crawling + zipping dots    |
     +-----------------------+------------+-------------------+----------------------------------------------+

     */

    // --- Size & Appearance ---
    // The absolute minimum size (in pixels) a firefly can have before perspective is applied.
    const float MIN_DOTS_SIZE = 4.0;
    // The maximum amount of extra random size added to the minimum.
    const float MAX_DOTS_SIZE = 12.0;
    // Applying 3D Perspective
    // An offset added to depth to ensure background dots stay visible.
    // The variable cannot be less than 1.0
    // This variable creates a nice bokeh effect.
    const float PERSPECTIVE_SCALE_OFFSET = 1.5;
    /*
                                   SIZE & APPEARANCE CONFIGURATIONS
    +-------------------+-----------+-----------+-----------+----------------------------------------------+
    | EFFECT NAME       | MIN_SIZE  | MAX_SIZE  | PERSP_OFF | VISUAL RESULT                                |
    |                   | (Base)    | (Random)  | (Offset)  |                                              |
    +-------------------+-----------+-----------+-----------+----------------------------------------------+
    | Standard Balanced |    4.0    |   12.0    |    1.5    | Natural look; nice variety and 3D depth.     |
    +-------------------+-----------+-----------+-----------+----------------------------------------------+
    | Uniform Dust      |    5.0    |    0.0    |    1.5    | All dots identical base size. Neat.          |
    +-------------------+-----------+-----------+-----------+----------------------------------------------+
    | High Variety      |    1.0    |   30.0    |    1.5    | Tiny specks mixed with huge giant orbs.      |
    +-------------------+-----------+-----------+-----------+----------------------------------------------+
    | Extreme Tunnel 3D |    4.0    |   12.0    |    1.1    | Back dots are microscopic; front are huge.   |
    +-------------------+-----------+-----------+-----------+----------------------------------------------+
    */

    // Colors (RGB)
    const float3 COL_GOLD     = float3(1.0, 0.9, 0.2);
    const float3 COL_EMERALD  = float3(0.2, 1.0, 0.4);
    const float3 COL_SKY      = float3(0.1, 0.6, 1.0);

    // --- LIGHT FLICKER CONFIGURATION ---
    // The highest frequency allowed (Fastest strobe effect).
    // Higher = more "nervous" energy; Lower = more calm.
    const float MAX_FLICK_SPEED = 7.0;
    // The lowest frequency allowed (Slowest pulse).
    // Prevents fireflies from looking "stuck" or frozen.
    const float MIN_FLICK_SPEED = 2.0;
    // The depth of the dimming effect.
    // 0.0 = No blinking (steady light).
    // 1.0 = High contrast (blinks all the way to black).
    const float FLICK_DIMMING_INTENSITY = 0.4;
    // The baseline brightness - ensures they never go 100% invisible
    const float FLICK_BRIGHTNESS_OFFSET = 0.6;
    
    // --- DEPTH FADING (The Fog) ---
    // The depth where the firefly is 0% visible (The "Deep Background")
    const float DEPTH_FADE_START = -1.2;
    // The depth where the firefly is 100% visible (The "Foreground")
    const float DEPTH_FADE_END   = 1.2;
    // A small adjustment to the Z-position to fine-tune when the fading starts
    const float ALPHA_DEPTH_OFFSET = 0.5;
    /*
                                      DEPTH FADING (The Fog)
     +----------------+-------------+-----------+-------------+-----------------------------------+
     | EFFECT         | START (0%)  | END (100%)| OFFSET (Str)| VISUAL RESULT                     |
     +----------------+-------------+-----------+-------------+-----------------------------------+
     | Standard 3D    |    -1.2     |    1.2    |     1.0     | Natural sphere; back dots are dim |
     +----------------+-------------+-----------+-------------+-----------------------------------+
     | Solid / Flat   |   -50.0     |    1.0    |     1.0     | Dense circle; no depth fading     |
     +----------------+-------------+-----------+-------------+-----------------------------------+
     | Front Dome     |     0.0     |    1.0    |     0.0     | Front half only (Bowl facing you) |
     +----------------+-------------+-----------+-------------+-----------------------------------+
     | Back Bowl      |     0.0     |   -1.0    |     0.0     | Back half only (Hollow shell)     |
     +----------------+-------------+-----------+-------------+-----------------------------------+
     | Ghostly        |    -1.2     |    1.2    |     0.2     | Very faint; dots fade out quickly |
     +----------------+-------------+-----------+-------------+-----------------------------------+
     | Hyper-Bright   |    -1.2     |    1.2    |     5.0     | Thick & glowing; back is bright   |
     +----------------+-------------+-----------+-------------+-----------------------------------+
     | Deep Inversion |     1.2     |   -1.2    |     1.0     | BACK is solid; FRONT is invisible |
     +----------------+-------------+-----------+-------------+-----------------------------------+
     */
    
    // --- Depth Normalization ---
    const float DEPTH_RANGE_SHIFT = 1.0;
    const float DEPTH_RANGE_SCALE = 0.5;

    // --- Global Controls & Timing ---
    
    // 1. Extract the animation speed from the first uniform slot.
    float speedMultiplier = uniforms.x;
    
    // 2. Scale the global clock. Higher speedMultiplier = faster rotation/wobble.
    float effectiveTime   = time * speedMultiplier;
    
    // 3. Extract the inner and outer bounds of the sphere shell.
    float innerRadius     = uniforms.y;
    float outerRadius     = uniforms.z;

    // --- Unique Seed Generation ---
    // VectorNoise picks a "random" value based on the dot's unique ID.
    // This ensures the randomness is consistent (the same dot always gets the same seed).
    
    // 1. Controls how far from the center the dot is (within the shell).
    float seedR      = VectorNoise(SEED_RADIUS);
    
    // 2. Controls how fast this specific dot rotates and blinks.
    float seedSpeed  = VectorNoise(SEED_SPEED);
    
    // 3. Controls the starting point (phase) of the dot's vertical bounce.
    float seedWobble = VectorNoise(SEED_WOBBLE);

    // --- Radial Distribution ---
    // Places the dot somewhere between the inner and outer shell boundaries.
    
    // 1. (outerRadius - innerRadius): Calculates the thickness of the shell.
    // 2. pow(seedR, RADIUS_POW): Curves the randomness.
    //    If RADIUS_POW > 1, dots cluster toward the inner center.
    //    If RADIUS_POW < 1, dots cluster toward the outer surface.
    float radius = innerRadius + ((outerRadius - innerRadius) * pow(seedR, RADIUS_POW));
    

    // --- Vertical Distribution Seed ---
    // It determines how far "up" (toward the North Pole) or "down" (toward the South Pole) the dot will be placed.
    // VectorNoise pulls a deterministic random value (0.0 to 1.0)
    // based on this specific dot's ID.
    
    // SEED_LAT: A constant offset used to ensure this "Latitude"
    //           randomness is different from the "Longitude" randomness.
    float latSeed = VectorNoise(SEED_LAT);

    // --- Horizontal Distribution Seed ---
    // It determines where the dot sits around the "Equator" of your sphere (0º to 360º).
    // Generates a random value between 0.0 and 1.0 for the dot's rotation.
    
    // SEED_LON: A unique constant that ensures the horizontal placement
    //           isn't the same as the vertical placement or the speed.
    float lonSeed = VectorNoise(SEED_LON);
    
    // --- Vertical Positioning (Z-Axis) ---
    // This transforms a 0...1 random value into a -1...1 coordinate.
    // In spherical math, this represents the height from the "South Pole" to the "North Pole".
    float z = NORMALIZED_TO_SIGNED_SCALE * latSeed - SIGNED_RANGE_CENTER;
    
    // --- Horizontal Radius Calculation ---
    // Uses the Pythagorean theorem ($x^2 + y^2 + z^2 = 1$) to find the
    // distance from the center-axis to the sphere's edge at height 'z'.
    
    // We use max() with SQRT_SAFE_MIN to prevent the square root of a
    // negative number, which would cause the dot to disappear (NaN).
    float rXY = sqrt(max(SQRT_SAFE_MIN, SPHERE_RADIUS - z * z));
    
    // --- Angular Position (Longitude) ---
    // Converts the 0...1 random value into a full 360-degree rotation.
    // lonSeed: The random decimal (0.0 to 1.0)
    // PI_TWO:  The constant for a full circle (2 * PI)
    float angle = PI_TWO * lonSeed;

    // --- Cartesian Coordinate Assembly ---
    // Converts spherical data (radius, angle, height) into 3D space (X, Y, Z).
    
    // 1. cos(angle) and sin(angle) turn the angle into X and Y directions.
    // 2. rXY scales those directions to the correct width for this 'z' height.
    // 3. The final float3 is multiplied by 'radius' to set the sphere's total size.
    float3 pos = float3(rXY * cos(angle), rXY * sin(angle), z) * radius;

    // --- Individual Speed Calculation ---
    // This ensures that some dots move slowly while others move faster.
    
    // seedSpeed: The random value (0.0 to 1.0) for this specific dot.
    // DOT_MIN_SPEED: The baseline speed (the slowest a dot can move).
    // DOT_SPEED_VARIANCE: The range of extra speed added on top of the minimum.
    float dotSpeedMultiplier = (seedSpeed * DOT_MIN_SPEED + DOT_SPEED_VARIANCE);
    
    // --- Animation State Calculation ---
    // Determines the current "journey" or rotation state of the dot.
    
    // dotSpeedMultiplier: How fast this specific dot travels.
    // effectiveTime:      The current time (often modified by global speed).
    
    // Result: A value that increases every frame, but at a different rate for every dot.
    float dotRotationProgress = dotSpeedMultiplier * effectiveTime;
    
    // --- Vertical Animation (Wobble) ---
    // Uses a sine wave to create a smooth, repeating up-and-down motion.
    
    // time: Continuous value that drives the animation.
    // seedWobble * PI_TWO: Gives each dot a unique starting point (phase)
    //                      so they don't all bounce at the exact same time.
    // WOBBLE_AMP: Controls how high/low the bounce goes.
    float wobble = sin(time + seedWobble * PI_TWO) * WOBBLE_AMP;
    
    // --- Trigonometric Rotation Components ---
    // Converts the linear "progress" into circular coordinates.
    
    // s (Sine):   Represents the vertical (Y) component of the rotation.
    // c (Cosine): Represents the horizontal (X) component of the rotation.
    float s = sin(dotRotationProgress);
    float c = cos(dotRotationProgress);
    
    // --- Final Position Transformation ---
    float3 rotPos;
    
    // 1. Rotation Logic (X and Z axis):
    // This rotates the point around the vertical Y-axis using a 2D rotation matrix.
    // It swaps X and Z coordinates based on the sine (s) and cosine (c).
    rotPos.x = pos.x * c - pos.z * s;
    rotPos.z = pos.x * s + pos.z * c;
    
    // 2. Vertical Movement (Y axis):
    // Adds the subtle 'bounce' or 'breathing' effect we calculated earlier.
    rotPos.y = pos.y + wobble;

    // --- Viewport & Depth Formatting ---
    
    // 1. Find the smallest side of the screen to use as a scaling reference.
    float minDimension = min(viewport.x, viewport.y);
    
    // 2. Create an Aspect Ratio multiplier.
    // This prevents the sphere from looking like an oval on widescreen monitors.
    float2 aspect = float2(minDimension / viewport.x, minDimension / viewport.y);
    
    // --- Depth Normalization ---
    // This is used for "Depth Shading" (making far dots darker or smaller).
    // Converts the Z-coordinate from a signed range (-1 to 1)
    // to a normalized range (0 to 1).
    
    // 1. (rotPos.z + 1.0) shifts the range from [-1...1] to [0...2]
    // 2. Multiplying by 0.5 shrinks that range down to [0...1]
    float depth = (rotPos.z + DEPTH_RANGE_SHIFT) * DEPTH_RANGE_SCALE;
    
    // --- Final Screen Projection ---
    // Converts our calculated 3D position into a 4D vector for the GPU.
    
    // 1. rotPos.xy:     Takes the X and Y (horizontal/vertical) positions.
    // 2. aspect:        Corrects for screen width/height so it's not stretched.
    // 3. FILL_SCALE:    A global multiplier to make the sphere bigger or smaller.
    // 4. depth:         Placed in the 'Z' slot to help the GPU handle layer ordering.
    // 5. 1.0:           The 'W' component, required for 4D matrix math (Standard).
    out.position = float4(rotPos.xy * aspect * FILL_SCALE, depth, 1.0);
    
    // --- Dynamic Point Sizing ---
    // Determines how large the dot appears based on its random seed and its distance from the camera.
    
    // 1. (MIN_DOTS_SIZE + seedR * MAX_DOTS_SIZE):
    //    Gives each dot a unique base size so they aren't all identical.
    
    // 2. (rotPos.z + PERSPECTIVE_SCALE_OFFSET):
    //    Multiplies the size based on the Z-depth. Front dots get larger,
    //    back dots get smaller, creating an illusion of depth.
    out.pointSize = (MIN_DOTS_SIZE + seedR * MAX_DOTS_SIZE) * (rotPos.z + PERSPECTIVE_SCALE_OFFSET);

    // --- Randomized Color Selection ---
    // Uses a "Ternary Operator" ladder to pick one of three colors.
    // seedR is a random value between 0.0 and 1.0.
    out.color = (seedR < 0.33) ? COL_GOLD     // If 0.0 - 0.32: Paint it Gold
        : (seedR < 0.66) ? COL_EMERALD        // If 0.33 - 0.65: Paint it Emerald
        : COL_SKY;                            // If 0.66 - 1.0: Paint it Sky Blue

    // --- Dynamic Flickering Effect ---
    // Uses a high-frequency sine wave to modulate the brightness of each dot.
    
    // 1. (seedSpeed * MAX_FLICK_SPEED + MIN_FLICK_SPEED):
    //    Gives each dot its own "blink rate." Some twinkle fast, others pulse slowly.
    
    // 2. sin(effectiveTime * speed):
    //    Oscillates the brightness up and down over time.
    
    // 3. * FLICK_DIMMING_INTENSITY + FLICK_BRIGHTNESS_OFFSET:
    //    Controls how dark the "dim" gets and how bright the "glow" stays.
    float flicker = sin(effectiveTime * (seedSpeed * MAX_FLICK_SPEED + MIN_FLICK_SPEED)) * FLICK_DIMMING_INTENSITY + FLICK_BRIGHTNESS_OFFSET;

    // --- Depth-Based Transparency (Alpha) ---
    // Uses smoothstep to create a soft transition based on the dot's Z-position.
    
    // 1. rotPos.z + ALPHA_DEPTH_OFFSET:
    //    Adjusts the Z-coordinate so the fade starts exactly where we want it.
    
    // 2. smoothstep(DEPTH_FADE_START, DEPTH_FADE_END, ...):
    //    Creates a smooth 0.0 to 1.0 gradient between two depth points.
    
    // 3. * flicker:
    //    Integrates the twinkling effect directly into the transparency.
    out.alpha = smoothstep(DEPTH_FADE_START, DEPTH_FADE_END, rotPos.z + ALPHA_DEPTH_OFFSET) * flicker;
    
    return out;
}

fragment half4 fireflyFragment(VertexOut in [[stage_in]],
                               float2 pointCoord [[point_coord]]) {
    const float2 POINT_CENTER = float2(0.5);
    const float MAX_RADIUS = 0.5;
    const float EDGE_FALLOFF_EXPONENT = 2.0;
    const float RADIUS_NORMALIZER     = 2.0;
    const float MAX_BRIGHTNESS = 1.0;
    
    // --- Radial Distance Calculation ---
    // Finds how far the current pixel is from the exact center of the point square.
    
    // pointCoord ranges from (0,0) at the top-left to (1,1) at the bottom-right.
    // distance() calculates the length between this pixel and the center (0.5, 0.5).
    float dist = distance(pointCoord, POINT_CENTER);
    
    // --- Circular Clipping ---
    // The GPU treats points as squares. This "discards" the corners
    // to create a circular shape.
    
    // MAX_RADIUS: (0.5) is the radius of the circle (since the point square is 1.0 wide).
    if (dist > MAX_RADIUS) discard_fragment(); // Tells the GPU to stop processing this pixel and draw nothing.
    
    // --- Soft Radial Falloff ---
    // Calculates a brightness curve based on how close the pixel is to the center.
    
    // 1. (dist * RADIUS_NORMALIZER: (2.0)):   Scales the distance from [0...0.5] to [0...1.0].
    // 2. (MAX_BRIGHTNESS: (1.0) - ...):    Inverts it so the center (0.0) is 1.0 (bright)
    //                    and the edge (1.0) is 0.0 (dark).
    // 3. pow(..., EDGE_FALLOFF_EXPONENT: (2.5)):  Applies a mathematical curve to make the light
    //                    fade out more naturally (exponentially).
    float glow = pow(MAX_BRIGHTNESS - dist * RADIUS_NORMALIZER, EDGE_FALLOFF_EXPONENT);

    // --- Final Color Assembly ---
    // Merges the base color, the calculated glow, and the depth-based alpha.
    
    // 1. in.color * glow: Multiplies the RGB color (e.g., Gold) by the
    //                     radial falloff, making the edges darker than the center.
    // 2. half3(...):      Ensures the color is in "half-precision" format for performance.
    // 3. in.alpha:        Applies the transparency we calculated in the vertex stage.
    
    return half4(half3(in.color * glow), in.alpha);
}
