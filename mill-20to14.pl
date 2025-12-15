#!/usr/bin/env perl
use strict;
use warnings;

my $blank_thickness = 20;
my $blank_x = 205;
my $blank_y = 100;


my $filename = "mill-20to14.gcode";
open(my $fh, '>', "$filename") or die "Cannot open $filename: $!";

my $tool_diameter = 30; ## mm
my $tool_radius = $tool_diameter / 2;

my $stepover = $tool_diameter * .5;

my $spindle_speed = 18000;     # RPM
my $feed_rate = 3000;
my $plunge_rate = 150;

my $safe_z = $blank_thickness + 5;
my $depth_of_cut = 2;

printf $fh "; Mill $blank_thickness to 14mm\n";
printf $fh "; Expect 0,0,0 to be bottom of $blank_thickness mm thick stock with dimension x=$blank_x y=$blank_y\n";
printf $fh "; feed $feed_rate depth of cut $depth_of_cut mm stepover $stepover \n\n";
print $fh "G21 ; Millimeters\n";
print $fh "G90 ; Absolute positioning\n";
print $fh "G17 ; XY plane\n";
print $fh "M3 S$spindle_speed ; Start spindle\n";
print $fh "G4 P2 ; Wait for spindle\n";
print $fh "G0 Z$safe_z ; Safe height\n\n";

my $current_z = $blank_thickness;
my $target_z = 14;

printf $fh "G0 X0 Y-$tool_radius \n";

my $max_x = $blank_x - $tool_radius;
my $max_y = $blank_y - $tool_radius;

while ($current_z > $target_z) {
    printf $fh "G1 Z$current_z F$plunge_rate\n";
    for (my $current_y = -$tool_radius; $current_y < $max_y; $current_y += ($stepover * 2)) {
	printf $fh "G1 Y$current_y\n";
	printf $fh "G1 X$max_x F$feed_rate\n";
	printf $fh "G1 Y%d\n", $current_y + $stepover;
	printf $fh "G1 X0 F$feed_rate\n";
    }
    $current_z -= $depth_of_cut;
    if ($current_z < $target_z) {
	$current_z = $target_z;
    }
    printf $fh "G0 Z$safe_z\n";
    printf $fh "G0 X0 Y0\n";
}

printf $fh "G0 Z$safe_z\n";
printf $fh "G0 X0 Y0\n";

close($fh);
