#!/usr/bin/env perl
use strict;
use warnings;
use Math::Trig;

# ============================================================================
# PARAMETERS - Adjust these for your specific build
# ============================================================================

# Pickup dimensions (mm)
my $pickup_long = 70;        # Long dimension of pickup
my $pickup_short = 40;         # Short dimension of pickup

# Ring dimensions (mm)
my $ring_width_long = 4;     # Ring width on long sides
my $ring_width_short = 9.5;    # Ring width on short sides
my $pickup_gap = 0.5;          # Gap around pickup (added to each side)
my $stock_margin = 3;          # Waste between stock edge and finished ring

# Taper (heights at each LONG edge, mm from bottom of stock)
# These are the heights at the two LONG sides of the ring
my $taper_height_bottom = 10;  # Height at bottom long edge (Y = start)
my $taper_height_top = 13;     # Height at top long edge (Y = end)

# Stock parameters
my $blank_thickness = 14;      # Thickness of stock (mm)

# Tool parameters
my $tool_diameter = 2.0;     # 1/8" ball nose mill in mm
my $tool_radius = $tool_diameter / 2;
my $out_rad = $tool_diameter;  # radius for outside edge.

my $ring_outer_lo_x = $stock_margin;
my $ring_outer_hi_x = $stock_margin + (2 * $ring_width_short) + $pickup_long + (2 * $pickup_gap);
my $ring_outer_lo_y = $stock_margin;
my $ring_outer_hi_y = $stock_margin + (2 * $ring_width_long) + $pickup_short + (2 * $pickup_gap);


# Screw parameters
my $screw_hole_dia = 3.125;    # Straight hole diameter
my $screw_head_dia = 4.0;      # Screw head diameter
my $screw_head_height = 1.6;   # Screw head height (for countersink depth)

# Machine parameters (adjusted for ebony)
my $spindle_speed = 18000;     # RPM
my $feed_rate = 750;           # Cutting feed rate (mm/min) - conservative for ebony
my $plunge_rate = 150;         # Plunge rate (mm/min) - slow for hard wood
my $safe_z_margin = 5;         # Safe Z above stock top
my $safe_z = $blank_thickness + $safe_z_margin;         

# Depth of cut parameters
my $max_depth_per_pass = $tool_diameter;  # Maximum depth per pass for surfacing
my $peck_depth = $tool_diameter * 2;      # Peck drilling depth per cycle (mm)
my $retract_height = 2.0;                 # Height to retract for chip clearing (mm)

# ============================================================================
# CALCULATIONS
# ============================================================================

# Inner cutout dimensions (pickup + gap on all sides)
my $inner_long = $pickup_long + 2 * $pickup_gap;
my $inner_short = $pickup_short + 2 * $pickup_gap;

# Outer ring dimensions
my $outer_long = $inner_long + 2 * ($ring_width_long + $ring_width_short);
my $outer_short = $inner_short + 2 * $ring_width_short;

# Calculate taper slope (change in Z per unit Y)
my $taper_slope = ($taper_height_top - $taper_height_bottom) / $outer_short;

# Countersink depth (conical recess for screw head)
my $countersink_depth = $screw_head_height + 0.5; # Extra 0.5mm for clearance

# Calculate Z height for a given Y position
sub calc_z_at_y {
    my ($y) = @_;
    my $y_offset = $y - ($stock_margin);
    return $taper_height_bottom + ($taper_slope * $y_offset);
}

# ============================================================================
# OUTPUT FILE
# ============================================================================

my $filename = sprintf ("pickup_ring_st%d_%d_%d.gcode", $blank_thickness, $taper_height_bottom, $taper_height_top);
open(my $fh, '>', "$filename") or die "Cannot open $filename: $!";

# Header
print $fh "; Operation 1: Surfacing and Holes\n";
print $fh "; Guitar Pickup Ring - Archtop\n";
print $fh "; Tool: ${tool_diameter}mm ball end mill\n";
print $fh ";\n";
print $fh "; Pickup: ${pickup_long}mm x ${pickup_short}mm\n";
print $fh "; Ring: ${outer_long}mm x ${outer_short}mm\n";
print $fh "; Stock: z ${blank_thickness}mm\n";
print $fh ";\n";
print $fh "; Taper from Z=$taper_height_bottom (bottom) to Z=$taper_height_top (top)\n";
print $fh "; Max depth per pass: ${max_depth_per_pass}mm\n";
print $fh ";\n";
print $fh "G21 ; Millimeters\n";
print $fh "G90 ; Absolute positioning\n";
print $fh "G17 ; XY plane\n";
print $fh "M3 S$spindle_speed ; Start spindle\n";
print $fh "G4 P2 ; Wait for spindle\n";
print $fh "G0 Z$safe_z ; Safe height\n\n";

# ============================================================================
# SURFACING WITH TAPER - MULTIPLE PASSES
# ============================================================================

print $fh "; ===== SURFACING WITH TAPER =====\n";
print $fh "; Milling in Y direction with X stepover\n";
print $fh "; Multiple Z passes at ${max_depth_per_pass}mm per pass\n\n";

my $stepover = $tool_diameter * 0.5; # 40% stepover
my $start_x = $stock_margin;
my $end_x = $pickup_long + $stock_margin;
my $start_y = $stock_margin;
my $end_y = $pickup_short + $stock_margin;

# Determine highest point on surface (for calculating number of passes)
my $max_surface_z = ($taper_height_bottom > $taper_height_top) ? $taper_height_bottom : $taper_height_top;

# Start from above the stock and work down
my $current_hi_y_z_level = $blank_thickness;
my $current_lo_y_z_level = $blank_thickness;
my $pass_num = 0;

my $last_pass = 0;

while (($current_hi_y_z_level > $taper_height_top) ||
       ($current_lo_y_z_level > $taper_height_bottom) ||
       $last_pass) {
    $pass_num++;
    $current_hi_y_z_level -= $max_depth_per_pass;
    $current_lo_y_z_level -= $max_depth_per_pass;

    my $effective_stepover = $stepover;
    my $effective_feed_rate = $feed_rate;
    if ($last_pass) {
	$effective_stepover /= 2;
	$effective_feed_rate *= 2;
    }
    
    # Don't go below the highest point of the taper surface
    if ($current_hi_y_z_level < $taper_height_top) {
	$current_hi_y_z_level = $taper_height_top;
    }
    if ($current_lo_y_z_level < $taper_height_bottom) {
	$current_lo_y_z_level = $taper_height_bottom;
    }

    print $fh "; === Z-level pass $pass_num at Zhi=$current_hi_y_z_level Zlo=$current_lo_y_z_level ===\n";
    
    my $this_x = $ring_outer_lo_x;
    my $direction = 1; # 1 for forward (Y+), -1 for reverse (Y-)
    
    while ($this_x < ($ring_outer_hi_x + $effective_stepover)) {
        if ($direction > 0) {
            # Forward pass (Y increasing)
            my $z_start = $current_lo_y_z_level;
            my $z_end = $current_hi_y_z_level;
            
            printf $fh "G0 X%.3f Y%.3f\n", $this_x, $ring_outer_lo_y;
            printf $fh "G1 Z%.3f F$plunge_rate\n", $z_start;
            printf $fh "G1 Y%.3f Z%.3f F$effective_feed_rate\n", $ring_outer_hi_y, $z_end;
        } else {
            # Reverse pass (Y decreasing)
            my $z_start = $current_hi_y_z_level;
            my $z_end = $current_lo_y_z_level;
            
            printf $fh "G0 X%.3f Y%.3f\n", $this_x, $ring_outer_hi_y;
            printf $fh "G1 Z%.3f F$plunge_rate\n", $z_start;
            printf $fh "G1 Y%.3f Z%.3f F$effective_feed_rate\n", $ring_outer_lo_y, $z_end;
        }
        
        print $fh "G0 Z$safe_z\n";
        $this_x += $effective_stepover;
        $direction *= -1;
    }

    unless (($current_hi_y_z_level > $taper_height_top) ||
	    ($current_lo_y_z_level > $taper_height_bottom)) {
	if ($last_pass == 1) {
	    $last_pass = 0;
	}
	else {
	    $last_pass = 1; }
    }

    print $fh "\n";
}

# ============================================================================
# SCREW HOLES
# ============================================================================

print $fh "; ===== SCREW HOLES =====\n\n";

# Calculate corner hole positions (1.5mm from edge to screw head edge)
my $hole_inset = 1.5 + ($screw_head_dia / 2);
my @corner_holes = (
    [$ring_outer_lo_x + $hole_inset, $ring_outer_lo_y + $hole_inset],  # Bottom-left
    [$ring_outer_hi_x - $hole_inset, $ring_outer_lo_y + $hole_inset],  # Bottom-right
    [$ring_outer_hi_x - $hole_inset, $ring_outer_hi_y - $hole_inset],  # Top-right
    [$ring_outer_lo_x + $hole_inset, $ring_outer_hi_y - $hole_inset],  # Top-left
);

# Mill countersunk holes at corners
for my $i (0 .. $#corner_holes) {
    my ($hx, $hy) = @{$corner_holes[$i]};
    my $z_top = calc_z_at_y($hy);
    
    print $fh "; Countersunk hole " . ($i + 1) . " at X=$hx Y=$hy\n";
    
    # Peck drill straight down - no circular motion
    # Tool diameter (3.175mm) will cut the hole size
    print $fh "G0 X$hx Y$hy Z$safe_z\n";
    print $fh "G0 Z" . ($z_top + $retract_height) . "\n";
    
    # Peck drilling cycle - straight plunges only
    my $current_depth = $z_top;
    my $peck_num = 0;
    
    while ($current_depth > 0) {
        $peck_num++;
        $current_depth -= $peck_depth;
        $current_depth = 0 if $current_depth < 0;
        
        print $fh "; Peck $peck_num to Z=$current_depth\n";
        printf $fh "G1 Z%.3f F$plunge_rate\n", $current_depth;
        
        # Retract to clear chips (unless this is the final depth)
        if ($current_depth > 0) {
            printf $fh "G0 Z%.3f ; Retract to clear chips\n", $z_top + $retract_height;
        }
    }
    
    # Retract from hole
    print $fh "G0 Z" . ($z_top + $retract_height) . "\n";
    
    # Mill countersink (single depth circle)
    print $fh "; Countersink recess (single pass)\n";
    my $cs_screw_gap = 0.3;
    my $cs_radius = ($screw_head_dia / 2) + $cs_screw_gap - $tool_radius;
    my $cs_z = $z_top - $countersink_depth;

    # Position on edge of circle
    # Put tool on edge of circle and use g2 to draw complete circle
    my $starting_x = $hx + $cs_radius;
    print $fh "G0 X$starting_x Y$hy\n";
    print $fh "G1 Z$cs_z F$plunge_rate\n";

    printf $fh "G2 X$starting_x Y$hy I-$cs_radius J0\n";
    if (0) {
	# Single circle at countersink depth
	for (my $a = 0; $a <= 360; $a += 10) {
	    my $rad = deg2rad($a);
	    my $x = $hx + $cs_radius * cos($rad);
	    my $y = $hy + $cs_radius * sin($rad);
	    printf $fh "G1 X%.3f Y%.3f F$feed_rate\n", $x, $y;
	}
    }
    
    print $fh "G0 Z$safe_z\n\n";
}

# Flat holes (centered on short sides, in middle of ring material)
my $flat_hole_x_left = $stock_margin + $ring_width_short / 2;
my $flat_hole_x_right = $ring_outer_hi_x - $ring_width_short / 2;
my $flat_hole_y = ($ring_outer_lo_y + $ring_outer_hi_y) / 2;

my @flat_holes = (
    [$flat_hole_x_left, $flat_hole_y],
    [$flat_hole_x_right, $flat_hole_y],
);

print $fh "; ===== FLAT HOLES (PICKUP MOUNTING) =====\n\n";

for my $i (0 .. $#flat_holes) {
    my ($hx, $hy) = @{$flat_holes[$i]};
    my $z_top = calc_z_at_y($hy);
    
    print $fh "; Flat hole " . ($i + 1) . " at X=$hx Y=$hy\n";
    
    # Peck drill straight down - no circular motion
    print $fh "G0 X$hx Y$hy Z$safe_z\n";
    print $fh "G0 Z" . ($z_top + $retract_height) . "\n";
    
    # Peck drilling cycle - straight plunges only
    my $current_depth = $z_top;
    my $peck_num = 0;
    
    while ($current_depth > 0) {
        $peck_num++;
        $current_depth -= $peck_depth;
        $current_depth = 0 if $current_depth < 0;
        
        print $fh "; Peck $peck_num to Z=$current_depth\n";
        printf $fh "G1 Z%.3f F$plunge_rate\n", $current_depth;
        
        # Retract to clear chips (unless this is the final depth)
        if ($current_depth > 0) {
            printf $fh "G0 Z%.3f ; Retract to clear chips\n", $z_top + $retract_height;
        }
    }
    
    print $fh "G0 Z$safe_z\n\n";
}

# ============================================================================
# CALCULATIONS
# ============================================================================

my $ring_inner_lo_x = $stock_margin + $ring_width_short;
my $ring_inner_hi_x = $stock_margin + $ring_width_short + $pickup_long + (2 * $pickup_gap);
my $ring_inner_lo_y = $stock_margin + $ring_width_long;
my $ring_inner_hi_y = $stock_margin + $ring_width_long + $pickup_short + (2 * $pickup_gap);

# Corner radius for outer profile (minimum 1/8" = 3.175mm)
my $outer_corner_radius = ($tool_radius < 3.175) ? 3.175 : $tool_radius;

# Inner corner radius (natural from tool)
my $inner_corner_radius = $tool_radius;

# ============================================================================
# OUTPUT FILE
# ============================================================================

# Header
print $fh "; Operation 2: Profile Cutting\n";
print $fh "; Guitar Pickup Ring - Archtop\n";
print $fh "; Tool: ${tool_diameter}mm ball end mill\n";
print $fh ";\n";
print $fh "; Inner cutout: ${inner_long}mm x ${inner_short}mm\n";
print $fh "; Outer profile: ${outer_long}mm x ${outer_short}mm\n";
print $fh "; Taper from Z=$taper_height_bottom (bottom) to Z=$taper_height_top (top)\n";
print $fh "; Max depth per pass: ${max_depth_per_pass}mm\n";
print $fh ";\n";
print $fh "; WORKPIECE MUST BE SCREWED DOWN BEFORE RUNNING\n";
print $fh ";\n";
print $fh "G21 ; Millimeters\n";
print $fh "G90 ; Absolute positioning\n";
print $fh "G17 ; XY plane\n";
print $fh "M3 S$spindle_speed ; Start spindle\n";
print $fh "G4 P2 ; Wait for spindle\n";
print $fh "G0 Z$safe_z ; Safe height\n\n";

# ============================================================================
# HELPER FUNCTIONS FOR ROUNDED RECTANGLES
# ============================================================================

# Generate points for a rounded rectangle path
sub rounded_rect_path {
    my ($cx, $cy, $len, $wid, $cr, $is_inner) = @_;
    my @points;
    
    # Half dimensions
    my $hl = $len / 2;
    my $hw = $wid / 2;
    
    # Adjust for tool radius
    my $offset = $is_inner ? $tool_radius : -$tool_radius;
    $hl += $offset;
    $hw += $offset;
    $cr += $offset if $is_inner;
    $cr -= $offset if !$is_inner;
    
    # Starting point (right side, middle)
    push @points, [$cx + $hl - $cr, $cy - $hw + $cr];
    
    # Bottom right corner
    for (my $a = 270; $a <= 360; $a += 5) {
        my $rad = deg2rad($a);
        my $x = $cx + $hl - $cr + $cr * cos($rad);
        my $y = $cy - $hw + $cr + $cr * sin($rad);
        push @points, [$x, $y];
    }
    
    # Right edge
    push @points, [$cx + $hl, $cy + $hw - $cr];
    
    # Top right corner
    for (my $a = 0; $a <= 90; $a += 5) {
        my $rad = deg2rad($a);
        my $x = $cx + $hl - $cr + $cr * cos($rad);
        my $y = $cy + $hw - $cr + $cr * sin($rad);
        push @points, [$x, $y];
    }
    
    # Top edge
    push @points, [$cx - $hl + $cr, $cy + $hw];
    
    # Top left corner
    for (my $a = 90; $a <= 180; $a += 5) {
        my $rad = deg2rad($a);
        my $x = $cx - $hl + $cr + $cr * cos($rad);
        my $y = $cy + $hw - $cr + $cr * sin($rad);
        push @points, [$x, $y];
    }
    
    # Left edge
    push @points, [$cx - $hl, $cy - $hw + $cr];
    
    # Bottom left corner
    for (my $a = 180; $a <= 270; $a += 5) {
        my $rad = deg2rad($a);
        my $x = $cx - $hl + $cr + $cr * cos($rad);
        my $y = $cy - $hw + $cr + $cr * sin($rad);
        push @points, [$x, $y];
    }
    
    # Bottom edge back to start
    push @points, [$cx + $hl - $cr, $cy - $hw];
    
    return @points;
}

# ============================================================================
# INNER POCKET (PICKUP CUTOUT)
# ============================================================================

print $fh "; ===== INNER POCKET (PICKUP CUTOUT) =====\n\n";

# Get Z range for the cut - use center Y as reference
my $z_top = $blank_thickness;
my $z_bottom = 0;

# Calculate number of passes
my $num_passes = int(($z_top - $z_bottom) / $max_depth_per_pass) + 1;
my $actual_doc = ($z_top - $z_bottom) / $num_passes;

print $fh "; Cutting inner pocket in $num_passes passes\n";
print $fh "; Depth per pass: $actual_doc mm\n\n";

print $fh "G0 Z$safe_z ; Safe height\n\n";
printf $fh "G0 X%.3f Y%.3f\n", $ring_inner_lo_x, $ring_inner_lo_y;

# calculate tool path from ring dimensions
my $tool_inner_lo_x = $ring_inner_lo_x - $tool_radius;
my $tool_inner_hi_x = $ring_inner_hi_x + $tool_radius;
my $tool_inner_lo_y = $ring_inner_lo_y - $tool_radius;
my $tool_inner_hi_y = $ring_inner_hi_y + $tool_radius;

for (my $pass = 1; $pass <= $num_passes; $pass++) {
    my $z_current = $z_top - ($actual_doc * $pass);
    $z_current = $z_bottom if $z_current < $z_bottom;
    
    print $fh "; Pass $pass at Z=$z_current\n";
    
    # for inner pocket radius will just be tool radius.
    printf $fh "G1 Z%.3f F$plunge_rate\n", $z_current;
    
    # Cut the path
    printf $fh "G1 X%.3f Y%.3f\n", $ring_inner_hi_x, $ring_inner_lo_y;
    printf $fh "G1 X%.3f Y%.3f\n", $ring_inner_hi_x, $ring_inner_hi_y;
    printf $fh "G1 X%.3f Y%.3f\n", $ring_inner_lo_x, $ring_inner_hi_y;
    printf $fh "G1 X%.3f Y%.3f\n", $ring_inner_lo_x, $ring_inner_lo_y;
}

print $fh "G0 Z$safe_z\n\n";

# ============================================================================
# OUTER PROFILE
# ============================================================================

print $fh "; ===== OUTER PROFILE =====\n\n";

# Reset for outer cut
$num_passes = int(($z_top - $z_bottom) / $max_depth_per_pass) + 1;
$actual_doc = ($z_top - $z_bottom) / $num_passes;

print $fh "; Cutting outer profile in $num_passes passes\n";
print $fh "; Depth per pass: $actual_doc mm\n\n";

print $fh "G0 Z$safe_z ; Safe height\n\n";
printf $fh "G0 X%.3f Y%.3f\n", $ring_outer_lo_x, $ring_outer_lo_y;

#first just cut square
# calculate tool path from ring dimensions
my $tool_outer_lo_x = $ring_outer_lo_x - $tool_radius;
my $tool_outer_hi_x = $ring_outer_hi_x + $tool_radius;
my $tool_outer_lo_y = $ring_outer_lo_y - $tool_radius;
my $tool_outer_hi_y = $ring_outer_hi_y + $tool_radius;
my $corner_x1 = $tool_outer_lo_x + $out_rad;
my $corner_y1 = $tool_outer_lo_y + $out_rad;
my $corner_x2 = $tool_outer_hi_x - $out_rad;
my $corner_y2 = $tool_outer_hi_y - $out_rad;

printf $fh "G1 X%.3f Y%.3f\n", $corner_x1, $tool_outer_lo_y;

for (my $pass = 1; $pass <= $num_passes; $pass++) {
    my $z_current = $z_top - ($actual_doc * $pass);
    $z_current = $z_bottom if $z_current < $z_bottom;
    
    print $fh "; Pass $pass at Z=$z_current\n";
    
    printf $fh "G1 Z%.3f F$plunge_rate\n", $z_current;
    
    # for outer pocket radius will be $out_rad.

    #start at bottom-lef corner, just before the arc
    printf $fh "G1 X%.3f Y%.3f\n", $corner_x1, $tool_outer_lo_y;

    # bottom side + bottom_right corner arc
    printf $fh "G1 X%.3f Y%.3f\n", $corner_x2, $tool_outer_lo_y;
    printf $fh "G3 X%.3f Y%.3f I0.0 J%.3f\n", $tool_outer_hi_x, $corner_y1, $out_rad; #arc to right-bottom

    # right side + top right corner arc
    printf $fh "G1 X%.3f Y%.3f\n", $tool_outer_hi_x, $corner_y2;
    printf $fh "G3 X%.3f Y%.3f I-%.3f J0.0\n", $corner_x2, $tool_outer_hi_y, $out_rad;

    # Top side + top-left corner arc
    printf $fh "G1 X%.3f Y%.3f\n", $corner_x1, $tool_outer_hi_y;
    printf $fh "G3 X%.3f Y%.3f I0.0 J-%.3f\n", $tool_outer_lo_x, $corner_y2, ($out_rad);

    # Left side + bottom-left corner arc
    printf $fh "G1 X%.3f Y%.3f\n", $tool_outer_lo_x, $corner_y1;
    printf $fh "G3 X%.3f Y%.3f I%.3f J0.0\n", $corner_x1, $tool_outer_lo_y, ($out_rad);
    
}
print $fh "G0 Z$safe_z\n\n";

# ============================================================================
# FOOTER
# ============================================================================

print $fh "; ===== END OF OPERATION  =====\n";
print $fh "G0 Z$safe_z\n";
print $fh "M5 ; Stop spindle\n";
print $fh "G0 X0 Y0 ; Return to origin\n";
print $fh "M2 ; End program\n";

close($fh);
print "Operation G-code written to operation2.gcode\n";
print "Stock size: z ${blank_thickness}mm\n";
print "Ring size: ${outer_long}mm x ${outer_short}mm\n";
print "Taper: ${taper_height_bottom}mm (bottom) to ${taper_height_top}mm (top)\n";
print "Max depth per pass: ${max_depth_per_pass}mm\n";
print "Screw hole: ${screw_hole_dia}mm, Head: ${screw_head_dia}mm\n";
print "Inner cutout: ${inner_long}mm x ${inner_short}mm\n";
print "Outer profile: ${outer_long}mm x ${outer_short}mm\n";
print "Taper: ${taper_height_bottom}mm (bottom) to ${taper_height_top}mm (top)\n";
print "Max depth per pass: ${max_depth_per_pass}mm\n";
print "Remember: Workpiece MUST be screwed down before running!\n";
