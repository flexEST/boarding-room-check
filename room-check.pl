#!/usr/bin/env perl
use strict;
use warnings;
use JSON::PP ();
use Getopt::Long qw(GetOptions);

my ($path, $help);
Getopt::Long::Configure(qw(no_auto_abbrev no_ignore_case));
if (!GetOptions('input=s' => \$path, 'help' => \$help) || @ARGV) { exit 2 }
if ($help) {
    print "Usage: perl room-check.pl --input PLAN.json\n";
    exit 0;
}
if (!defined $path) { print STDERR "Missing --input PLAN.json (see --help)\n"; exit 2 }

sub object {
    my ($item, $label) = @_;
    die "$label must be an object\n" unless ref($item) eq 'HASH';
}
sub array {
    my ($item, $label) = @_;
    die "$label must be an array\n" unless ref($item) eq 'ARRAY';
    return @$item;
}
sub id {
    my ($v, $label) = @_;
    die "$label must be a short identifier\n"
        unless defined($v) && !ref($v) && $v =~ /\A[A-Za-z][A-Za-z0-9_.-]{0,63}\z/;
    return $v;
}
sub integer_value {
    my ($v, $label, $lo) = @_;
    die "$label must be an integer between $lo and 1000000\n"
        unless defined($v) && !ref($v) && $v =~ /\A(?:0|[1-9][0-9]{0,6})\z/ && $v >= $lo && $v <= 1_000_000;
    return 0 + $v;
}
sub flag {
    my ($v, $label) = @_;
    die "$label must be a JSON boolean\n" unless JSON::PP::is_bool($v);
    return $v ? 1 : 0;
}
sub check {
    my ($doc) = @_;
    object($doc, 'plan');
    my $ratio = integer_value($doc->{students_per_chaperone}, 'students_per_chaperone', 1);
    my (%people, %rooms, %assigned, %seen_rows, %needs, %counts, @issues);
    my $count = 0;
    for my $p (array($doc->{roster}, 'roster')) {
        object($p, 'roster entry ' . ++$count);
        my $i = id($p->{id}, "roster entry $count id");
        die "Duplicate roster id $i\n" if exists $people{$i};
        my $role = $p->{role};
        die "Invalid role for $i\n" unless defined($role) && !ref($role) && ($role eq 'student' || $role eq 'chaperone');
        $people{$i} = { role => $role, accessible => flag($p->{needs_accessible_bed}, "$i needs_accessible_bed") };
    }
    die "roster cannot be empty\n" unless keys %people;
    $count = 0;
    for my $r (array($doc->{rooms}, 'rooms')) {
        object($r, 'room entry ' . ++$count);
        my $i = id($r->{id}, "room entry $count id");
        die "Duplicate room id $i\n" if exists $rooms{$i};
        my $cap = integer_value($r->{beds}, "$i beds", 1);
        my $acc = integer_value($r->{accessible_beds}, "$i accessible_beds", 0);
        die "$i accessible_beds exceeds total beds\n" if $acc > $cap;
        $rooms{$i} = { beds => $cap, accessible_beds => $acc };
    }
    die "rooms cannot be empty\n" unless keys %rooms;
    $count = 0;
    for my $a (array($doc->{assignments}, 'assignments')) {
        object($a, 'assignment ' . ++$count);
        my $person = id($a->{person}, "assignment $count person");
        my $room = id($a->{room}, "assignment $count room");
        $seen_rows{$person}{$room}++;
        next unless exists $people{$person} && exists $rooms{$room};
        next if $assigned{$person}{$room}++;
        my $role = $people{$person}{role};
        $counts{$room}{$role}++;
        push @{$needs{$room}}, $person if $people{$person}{accessible};
    }
    for my $person (sort keys %seen_rows) {
        for my $room (sort keys %{$seen_rows{$person}}) {
            my $rows = $seen_rows{$person}{$room};
            my %detail = (person => $person, room => $room);
            push @issues, {code => 'unknown_person', %detail} unless exists $people{$person};
            push @issues, {code => 'unknown_room', %detail} unless exists $rooms{$room};
            push @issues, {code => 'duplicate_row', %detail, rows => $rows} if $rows > 1;
        }
    }
    my %split_chaperones;
    for my $person (sort keys %people) {
        my @rooms = exists $assigned{$person} ? sort keys %{$assigned{$person}} : ();
        push @issues, {code => 'unassigned_person', person => $person} unless @rooms;
        if (@rooms > 1) {
            push @issues, {code => 'multiple_rooms', person => $person, rooms => \@rooms};
            $split_chaperones{$_}++ for $people{$person}{role} eq 'chaperone' ? @rooms : ();
        }
    }
    my @summary;
    for my $room (sort keys %rooms) {
        my $student = $counts{$room}{student} // 0;
        my $adult = $counts{$room}{chaperone} // 0;
        my $credited = $adult - ($split_chaperones{$room} // 0);
        my @accessible = sort @{$needs{$room} // []};
        my $used = $student + $adult;
        my $required = CORE::int(($student + $ratio - 1) / $ratio);
        my ($beds, $access) = @{$rooms{$room}}{qw(beds accessible_beds)};
        push @summary, {room => $room, beds => $beds, occupants => $used, students => $student,
            chaperones => $adult, credited_chaperones => $credited, required_chaperones => $required,
            accessible_beds => $access, accessible_needed => scalar(@accessible)};
        push @issues, {code => 'capacity', room => $room, beds => $beds, occupants => $used} if $used > $beds;
        push @issues, {code => 'accessibility', room => $room, accessible_beds => $access,
            accessible_needed => scalar(@accessible), people => \@accessible} if @accessible > $access;
        push @issues, {code => 'supervision', room => $room, credited_chaperones => $credited,
            required_chaperones => $required} if $credited < $required;
    }
    return { result => @issues ? 'review' : 'pass', rooms => \@summary, issues => \@issues };
}
my $json = JSON::PP->new->utf8->canonical->pretty;
my $out = eval {
    open my $fh, '<:raw', $path or die "Cannot open input: $!\n";
    local $/;
    my $input = <$fh>;
    close $fh or die "Cannot close input: $!\n";
    die "Empty input\n" unless defined $input;
    check($json->decode($input));
};
if (!$out) { print STDERR "Invalid plan: $@"; exit 2 }
print $json->encode($out);
exit(@{$out->{issues}} ? 1 : 0);
