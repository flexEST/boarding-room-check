use strict;
use warnings;
use Test::More;
use JSON::PP;
use File::Temp qw(tempfile);
use IPC::Open3;
use Symbol 'gensym';

sub cli {
    my (@args) = @_;
    my $err = gensym;
    my $pid = open3(my $in, my $out, $err, $^X, 'room-check.pl', @args);
    close $in;
    my ($stdout, $stderr);
    { local $/; $stdout = <$out> // ''; $stderr = <$err> // ''; }
    close $out;
    close $err;
    waitpid($pid, 0);
    return ($? >> 8, $stdout, $stderr);
}
sub case_file {
    my ($doc) = @_;
    my ($fh, $name) = tempfile(UNLINK => 1);
    print {$fh} encode_json($doc);
    close $fh;
    return $name;
}
sub load_fixture {
    my ($path) = @_;
    open my $f, '<', $path or die $!;
    local $/;
    return decode_json(<$f>);
}
my ($exit, $out, $err) = cli('--help');
is($exit, 0, 'help succeeds');
like($out, qr/Usage/, 'usage is discoverable');
($exit, $out, $err) = cli('--input', 'examples/plan.json');
is($exit, 0, 'clean manifest passes');
my $pass = decode_json($out);
is_deeply($pass->{issues}, [], 'clean report has no issues');
is($pass->{rooms}[0]{occupants}, 4, 'adults consume beds');
is($pass->{rooms}[0]{required_chaperones}, 1, 'exact ratio boundary');
($exit, $out, $err) = cli('--input', 'examples/review.json');
is($exit, 1, 'problem manifest reviewed');
my $review = decode_json($out);
my %issue;
$issue{$_->{code}}++ for @{$review->{issues}};
is_deeply(\%issue, { duplicate_row=>1, unknown_room=>1, unknown_person=>1,
    unassigned_person=>1, multiple_rooms=>2, capacity=>1, accessibility=>1, supervision=>1 },
    'room and assignment findings are independent');
is($review->{rooms}[0]{occupants}, 4, 'duplicate assignment row does not use a second bed');
is($review->{rooms}[0]{credited_chaperones}, 0, 'split adult does not count for supervision');
is($review->{rooms}[1]{occupants}, 3, 'conflicted assignments consume a bed in both rooms');
my $p = load_fixture('examples/review.json');
$p->{assignments} = [reverse @{$p->{assignments}}];
$p->{rooms} = [reverse @{$p->{rooms}}];
$p->{roster} = [reverse @{$p->{roster}}];
my (undef, $shuffled) = cli('--input', case_file($p));
is($shuffled, $out, 'report is stable independent of input order');
$p = load_fixture('examples/plan.json');
$p->{students_per_chaperone} = 2;
($exit, $out, $err) = cli('--input', case_file($p));
is($exit, 1, 'three students need two chaperones at max ratio two');
is(decode_json($out)->{rooms}[0]{required_chaperones}, 2, 'fraction rounds up');
$p->{rooms}[0]{accessible_beds} = 5;
($exit, $out, $err) = cli('--input', case_file($p));
is($exit, 2, 'invalid bed counts rejected before audit');
is($out, '', 'no misleading report on invalid input');
like($err, qr/accessible_beds exceeds/, 'invalid input diagnostic identifies issue');
$p = load_fixture('examples/plan.json');
push @{$p->{roster}}, $p->{roster}[0];
($exit, $out, $err) = cli('--input', case_file($p));
is($exit, 2, 'duplicate roster identity is malformed rather than merged');
like($err, qr/Duplicate roster id S1/, 'duplicate roster identity diagnosed');
done_testing();
