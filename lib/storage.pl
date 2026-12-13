#!/usr/bin/env perl
# KRNL AI JSON storage helper (portable fallback for Git Bash, Perl core only).
# Mirrors lib/storage.py. Writes are atomic and corrupt files are backed up.

use strict;
use warnings;
use FindBin qw($RealBin);
use File::Basename qw(dirname basename);
use File::Path qw(make_path);
use File::Copy qw(copy);
use POSIX qw(strftime);
use JSON::PP;
use Encode qw(decode encode);
use File::Spec;

binmode(STDOUT, ':encoding(UTF-8)');
binmode(STDERR, ':encoding(UTF-8)');
binmode(STDIN, ':raw');

my $JSON = JSON::PP->new->canonical;

# Command-line arguments arrive as UTF-8 bytes; decode them once so JSON output
# is not double-encoded on Windows.
for my $arg (@ARGV) {
    next if utf8::is_utf8($arg);
    my $decoded = eval { decode('UTF-8', $arg) };
    $arg = $decoded if defined $decoded;
}

my @DEFAULT_RANKS = (
    { name => 'Recruit',    score => 0 },
    { name => 'Private',    score => 100 },
    { name => 'Corporal',   score => 300 },
    { name => 'Sergeant',   score => 600 },
    { name => 'Lieutenant', score => 1000 },
    { name => 'Captain',    score => 1500 },
    { name => 'Major',      score => 2100 },
    { name => 'Colonel',    score => 2800 },
    { name => 'General',    score => 3600 },
);

my %DEFAULT_CONFIG = (
    history_limit   => 500,
    memory_limit    => 500,
    llm_enabled     => 0,
    llm_endpoint    => '',
    llm_model       => '',
    llm_api_key_env => 'KRNL_LLM_API_KEY',
    llm_timeout     => 20,
);

my %STOPWORD = map { $_ => 1 } qw(
    about after again all also and any are because been before being but can could
    did does doing for from get got had has have her here him his how into its just
    like me more most much my not now of on one only or other our out over really
    should some tell than that the their them then there these they thing think this
    those through to too under until very was were what when where which while who
    why will with would you your yours yourself hello hi hey thanks thank please
    remember memory know feel feeling good bad sad tired stressed happy okay ok
);

sub now_string { return strftime('%Y-%m-%d %H:%M:%S', localtime); }

sub root_dir {
    return $ENV{KRNL_ROOT} if defined($ENV{KRNL_ROOT}) && length($ENV{KRNL_ROOT});
    return dirname($RealBin);
}

sub storage_dir {
    my $override = defined($ENV{KRNL_STORAGE_DIR}) ? $ENV{KRNL_STORAGE_DIR} : '';
    $override =~ s/^\s+|\s+$//g;
    return $override if length($override);
    return root_dir() . '/storage';
}

sub path_for { return storage_dir() . '/' . $_[0]; }

sub one_line {
    my $s = defined($_[0]) ? "$_[0]" : '';
    $s =~ s/\s+/ /g;
    $s =~ s/^\s+|\s+$//g;
    return $s;
}

sub as_int {
    my ($value, $fallback) = @_;
    $fallback = 0 unless defined $fallback;
    return $fallback unless defined($value) && "$value" =~ /^-?\d+$/;
    return int($value);
}

sub atomic_write {
    my ($path, $data) = @_;
    my $dir = dirname($path);
    make_path($dir) unless -d $dir;
    my $tmp = $path . '.tmp.' . $$;
    open(my $fh, '>:raw', $tmp) or die "cannot write $tmp: $!";
    print {$fh} JSON::PP->new->canonical->pretty->utf8->encode($data);
    close($fh) or die "cannot close $tmp: $!";
    unlink($path) if -e $path;
    rename($tmp, $path) or die "cannot replace $path: $!";
}

sub backup_file {
    my ($path, $reason) = @_;
    my $stamp = strftime('%Y%m%d-%H%M%S', localtime);
    my $backup = "$path.corrupt-$stamp-$$";
    my $detail = '';
    if (copy($path, $backup)) { $detail = '; backup: ' . basename($backup); }
    print STDERR "[storage] warning: " . basename($path)
        . " unreadable ($reason); using defaults$detail\n";
}

sub load_json {
    my ($name, $default, $validate) = @_;
    my $path = path_for($name);
    if (!-e $path) {
        my $data = $default->();
        atomic_write($path, $data);
        return $data;
    }
    my $raw = '';
    if (open(my $fh, '<:raw', $path)) {
        local $/;
        $raw = <$fh>;
        close($fh);
    } else {
        backup_file($path, 'read failure');
        my $data = $default->();
        atomic_write($path, $data);
        return $data;
    }
    my $decoded;
    my $ok = eval { $decoded = decode_json($raw); 1 };
    if (!$ok || ref($decoded) eq '') {
        backup_file($path, 'invalid JSON');
        my $data = $default->();
        atomic_write($path, $data);
        return $data;
    }
    my $normalised;
    $ok = eval { $normalised = $validate->($decoded); 1 };
    if (!$ok || !defined $normalised) {
        backup_file($path, 'invalid structure');
        my $data = $default->();
        atomic_write($path, $data);
        return $data;
    }
    return $normalised;
}

# --- NORMALISERS ---

sub ranks {
    my $path = path_for('ranks.json');
    if (!-e $path) {
        my @copy = map { { name => $_->{name}, score => $_->{score} } } @DEFAULT_RANKS;
        atomic_write($path, \@copy);
        return \@copy;
    }
    my $raw = '';
    if (open(my $fh, '<:raw', $path)) { local $/; $raw = <$fh>; close($fh); }
    my $data = eval { decode_json($raw) };
    my @out;
    if (ref($data) eq 'ARRAY') {
        for my $item (@$data) {
            next unless ref($item) eq 'HASH';
            my $name = one_line($item->{name});
            next unless length($name);
            push @out, { name => $name, score => as_int($item->{score}, 0) };
        }
    }
    if (!@out) {
        backup_file($path, 'invalid rank table');
        @out = map { { name => $_->{name}, score => $_->{score} } } @DEFAULT_RANKS;
        atomic_write($path, \@out);
        return \@out;
    }
    @out = sort { $a->{score} <=> $b->{score} } @out;
    return \@out;
}

sub rank_for_xp {
    my ($xp, $ranks) = @_;
    my $name = $ranks->[0]{name};
    for my $item (@$ranks) {
        if ($xp >= $item->{score}) { $name = $item->{name}; }
        else { last; }
    }
    return $name;
}

sub rank_info {
    my ($xp, $ranks) = @_;
    my $index = 0;
    for my $i (0 .. $#$ranks) {
        if ($xp >= $ranks->[$i]{score}) { $index = $i; }
        else { last; }
    }
    my $current = $ranks->[$index];
    my ($next_name, $next_xp, $remaining, $progress, $at_max);
    if ($index + 1 <= $#$ranks) {
        my $next = $ranks->[$index + 1];
        $next_name = $next->{name};
        $next_xp = $next->{score};
        $remaining = $next_xp - $xp;
        $remaining = 0 if $remaining < 0;
        my $span = $next_xp - $current->{score};
        $span = 1 if $span < 1;
        $progress = int(($xp - $current->{score}) * 100 / $span);
        $progress = 0 if $progress < 0;
        $progress = 100 if $progress > 100;
        $at_max = 0;
    } else {
        ($next_name, $next_xp, $remaining, $progress, $at_max) = ($current->{name}, $current->{score}, 0, 100, 1);
    }
    return {
        rank => $current->{name}, next_rank => $next_name, next_xp => $next_xp,
        remaining => $remaining, progress => $progress, index => $index,
        total => scalar(@$ranks), at_max => $at_max,
    };
}

sub default_profile {
    my $now = now_string();
    return {
        name => 'Commander', title => 'Commander', rank => 'Recruit',
        xp => 0, messages => 0, stress => 0, study => '', goal => '',
        created => $now, updated => $now, last_seen => $now,
    };
}

sub normalise_profile {
    my ($raw) = @_;
    die 'profile root must be an object' unless ref($raw) eq 'HASH';
    my $data = default_profile();
    for my $key (qw(name title study goal created updated last_seen)) {
        my $value = exists($raw->{$key}) ? one_line($raw->{$key}) : $data->{$key};
        $data->{$key} = $value;
    }
    $data->{name} = 'Commander' unless length($data->{name});
    $data->{title} = 'Commander' unless length($data->{title});
    for my $key (qw(xp messages stress)) {
        $data->{$key} = as_int($raw->{$key}, 0);
        $data->{$key} = 0 if $data->{$key} < 0;
    }
    $data->{rank} = rank_for_xp($data->{xp}, ranks());
    return $data;
}

sub default_memory { return { facts => [], next_id => 1 }; }

sub normalise_memory {
    my ($raw) = @_;
    my ($facts, $claimed_next);
    if (ref($raw) eq 'ARRAY') { $facts = $raw; $claimed_next = 1; }
    elsif (ref($raw) eq 'HASH') { $facts = $raw->{facts}; $claimed_next = $raw->{next_id}; }
    else { die 'memory root must be an object or list'; }
    $facts = [] unless defined $facts;
    die 'memory facts must be a list' unless ref($facts) eq 'ARRAY';
    my (@cleaned, $max_id);
    $max_id = 0;
    for my $item (@$facts) {
        my ($text, $rid, $created, $source);
        if (!ref($item)) { ($text, $rid, $created, $source) = ($item, 0, '', 'legacy'); }
        elsif (ref($item) eq 'HASH') {
            $text = $item->{text};
            $rid = as_int($item->{id}, 0);
            $created = one_line($item->{created});
            $source = one_line($item->{source});
            $source = 'legacy' unless length($source);
        } else { next; }
        $text = one_line($text);
        next unless length($text);
        $max_id = $rid if $rid > $max_id;
        push @cleaned, { id => $rid, text => $text, created => $created, source => $source };
    }
    my (%used, $next_id);
    $next_id = $max_id + 1;
    for my $item (@cleaned) {
        if ($item->{id} <= 0 || $used{$item->{id}}) {
            $item->{id} = $next_id;
            $next_id++;
        }
        $used{$item->{id}} = 1;
    }
    $claimed_next = as_int($claimed_next, 1);
    $next_id = $claimed_next if $claimed_next > $next_id;
    $next_id = 1 if $next_id < 1;
    return { facts => \@cleaned, next_id => $next_id };
}

sub default_history { return { entries => [] }; }

sub normalise_history {
    my ($raw) = @_;
    my $entries;
    if (ref($raw) eq 'ARRAY') { $entries = $raw; }
    elsif (ref($raw) eq 'HASH') { $entries = $raw->{entries}; }
    else { die 'history root must be an object or list'; }
    $entries = [] unless defined $entries;
    die 'history entries must be a list' unless ref($entries) eq 'ARRAY';
    my @out;
    for my $item (@$entries) {
        next unless ref($item) eq 'HASH';
        push @out, {
            time => one_line($item->{time}),
            user => defined($item->{user}) ? "$item->{user}" : '',
            ai => defined($item->{ai}) ? "$item->{ai}" : '',
            intent => one_line($item->{intent}) || 'unknown',
        };
    }
    return { entries => \@out };
}

sub normalise_config {
    my ($raw) = @_;
    die 'config root must be an object' unless ref($raw) eq 'HASH';
    my %data = %DEFAULT_CONFIG;
    for my $key (qw(llm_endpoint llm_model llm_api_key_env)) {
        $data{$key} = one_line($raw->{$key}) if exists $raw->{$key};
    }
    for my $key (qw(history_limit memory_limit llm_timeout)) {
        $data{$key} = as_int($raw->{$key}, $data{$key}) if exists $raw->{$key};
        $data{$key} = 0 if $data{$key} < 0;
    }
    if (exists $raw->{llm_enabled}) {
        my $value = $raw->{llm_enabled};
        $data{llm_enabled} = (!ref($value) && "$value" =~ /^(1|true|yes|on)$/i) ? 1 : 0;
    }
    return \%data;
}

sub load_profile { return load_json('profile.json', \&default_profile, \&normalise_profile); }
sub load_memory { return load_json('memory.json', \&default_memory, \&normalise_memory); }
sub load_history { return load_json('history.json', \&default_history, \&normalise_history); }
sub load_config { return load_json('config.json', sub { return { %DEFAULT_CONFIG }; }, \&normalise_config); }

sub migrate_legacy {
    my $override = defined($ENV{KRNL_STORAGE_DIR}) ? $ENV{KRNL_STORAGE_DIR} : '';
    $override =~ s/^\s+|\s+$//g;
    if (length($override)) {
        my $default = File::Spec->rel2abs(root_dir() . '/storage');
        my $given = File::Spec->rel2abs($override);
        return unless lc($default) eq lc($given);
    }
    return unless !defined($ENV{KRNL_IMPORT_LEGACY}) || $ENV{KRNL_IMPORT_LEGACY} eq '1';
    my $legacy = root_dir() . '/source';
    my ($profile_path, $memory_path, $history_path) = (path_for('profile.json'), path_for('memory.json'), path_for('history.json'));
    my $legacy_user = "$legacy/user.json";
    if (!-e $profile_path && -e $legacy_user) {
        my $raw = '';
        if (open(my $fh, '<:raw', $legacy_user)) { local $/; $raw = <$fh>; close($fh); }
        my $old = eval { decode_json($raw) };
        if (ref($old) eq 'HASH') {
            my $seed = {
                name => $old->{name}, title => 'Commander', xp => $old->{xp},
                stress => $old->{stress}, messages => $old->{messages},
                study => $old->{study}, goal => $old->{goal},
            };
            my $data = eval { normalise_profile($seed) };
            if ($data) { $data->{updated} = $data->{last_seen} = now_string(); atomic_write($profile_path, $data); }
        }
    }
    my $legacy_memory = "$legacy/memory.json";
    return unless -e $legacy_memory;
    my $raw = '';
    if (open(my $fh, '<:raw', $legacy_memory)) { local $/; $raw = <$fh>; close($fh); }
    my $old = eval { decode_json($raw) };
    return unless ref($old) eq 'HASH';
    if (!-e $memory_path && ref($old->{facts}) eq 'ARRAY' && @{$old->{facts}}) {
        my $data = eval { normalise_memory({ facts => $old->{facts} }) };
        atomic_write($memory_path, $data) if $data;
    }
    if (!-e $history_path && ref($old->{conversation_log}) eq 'ARRAY' && @{$old->{conversation_log}}) {
        my @entries;
        for my $item (@{$old->{conversation_log}}) {
            next unless ref($item) eq 'HASH';
            push @entries, {
                time => one_line($item->{time}), user => "$item->{user}",
                ai => "$item->{ai}", intent => 'legacy',
            };
        }
        my $data = eval { normalise_history({ entries => \@entries }) };
        atomic_write($history_path, $data) if $data;
    }
}

sub fact_line {
    my ($item) = @_;
    my $created = one_line($item->{created});
    $created = '-' unless length($created);
    return $item->{id} . "\t" . $created . "\t" . one_line($item->{text});
}

sub cmd_init {
    make_path(storage_dir()) unless -d storage_dir();
    migrate_legacy();
    ranks();
    my $profile = load_profile();
    $profile->{last_seen} = now_string();
    atomic_write(path_for('profile.json'), $profile);
    load_memory();
    load_history();
    load_config();
    return 0;
}

sub cmd_memory_add {
    my @args = @_;
    if (!@args) { print STDERR "[storage] error: memory-add needs text\n"; return 2; }
    my $text = one_line($args[0]);
    my $source = @args > 1 ? one_line($args[1]) : 'command';
    if (!length($text)) { print STDERR "[storage] error: empty memory\n"; return 2; }
    my $data = load_memory();
    my $config = load_config();
    my $limit = as_int($config->{memory_limit}, 0);
    my $folded = lc($text);
    for my $item (@{$data->{facts}}) {
        if (lc($item->{text}) eq $folded) {
            print 'id=' . $item->{id} . "\n";
            print 'count=' . scalar(@{$data->{facts}}) . "\n";
            print "duplicate=1\n";
            return 0;
        }
    }
    if ($limit && scalar(@{$data->{facts}}) >= $limit) {
        print STDERR "[storage] error: memory limit reached ($limit); forget something first\n";
        return 3;
    }
    my $rid = as_int($data->{next_id}, 1);
    $rid = 1 if $rid < 1;
    my %used = map { $_->{id} => 1 } @{$data->{facts}};
    $rid++ while $used{$rid};
    push @{$data->{facts}}, {
        id => $rid, text => $text, created => now_string(), source => $source || 'command',
    };
    $data->{next_id} = $rid + 1;
    atomic_write(path_for('memory.json'), $data);
    print 'id=' . $rid . "\n";
    print 'count=' . scalar(@{$data->{facts}}) . "\n";
    print "duplicate=0\n";
    return 0;
}

sub cmd_memory_list {
    my $data = load_memory();
    print fact_line($_) . "\n" for @{$data->{facts}};
    return 0;
}

sub cmd_memory_count { print scalar(@{load_memory()->{facts}}) . "\n"; return 0; }

sub cmd_memory_forget {
    my @args = @_;
    if (!@args) { print STDERR "[storage] error: memory-forget needs an id\n"; return 2; }
    my $data = load_memory();
    my $wanted = lc(one_line($args[0]));
    my $victim;
    if ($wanted eq 'last' && @{$data->{facts}}) { $victim = $data->{facts}[-1]; }
    elsif ($wanted =~ /^#?(\d+)$/) {
        my $number = int($1);
        for my $item (@{$data->{facts}}) {
            if ($item->{id} == $number) { $victim = $item; last; }
        }
    }
    if (!$victim) {
        print "removed=0\n";
        print 'count=' . scalar(@{$data->{facts}}) . "\n";
        return 1;
    }
    my @kept = grep { $_->{id} != $victim->{id} } @{$data->{facts}};
    $data->{facts} = \@kept;
    atomic_write(path_for('memory.json'), $data);
    print "removed=1\n";
    print 'count=' . scalar(@kept) . "\n";
    return 0;
}

sub query_tokens {
    my ($text) = @_;
    my @tokens = lc($text) =~ /([a-z0-9_]{3,})/g;
    my (@out, %seen);
    for my $token (@tokens) {
        next if $STOPWORD{$token} || $seen{$token};
        push @out, $token;
        $seen{$token} = 1;
        last if @out >= 12;
    }
    return @out;
}

sub cmd_memory_search {
    my $query = join(' ', @_);
    my @tokens = query_tokens($query);
    return 0 unless @tokens;
    my @scored;
    for my $item (@{load_memory()->{facts}}) {
        my $haystack = lc($item->{text});
        my $score = 0;
        $score++ for grep { index($haystack, $_) >= 0 } @tokens;
        push @scored, [$score, $item->{id}, $item] if $score;
    }
    @scored = sort { $b->[0] <=> $a->[0] || $b->[1] <=> $a->[1] } @scored;
    my $limit = @scored > 3 ? 3 : scalar(@scored);
    for my $row (@scored[0 .. $limit - 1]) { print fact_line($row->[2]) . "\n"; }
    return 0;
}

sub cmd_history_add {
    my @args = @_;
    if (@args < 2) { print STDERR "[storage] error: history-add needs user and ai text\n"; return 2; }
    my ($user, $ai) = ($args[0], $args[1]);
    my $intent = @args > 2 ? one_line($args[2]) : 'unknown';
    my $data = load_history();
    push @{$data->{entries}}, {
        time => now_string(), user => "$user", ai => "$ai", intent => $intent || 'unknown',
    };
    my $config = load_config();
    my $limit = as_int($config->{history_limit}, 0);
    if ($limit && scalar(@{$data->{entries}}) > $limit) {
        my @tail = @{$data->{entries}}[-$limit .. -1];
        $data->{entries} = \@tail;
    }
    atomic_write(path_for('history.json'), $data);
    print 'count=' . scalar(@{$data->{entries}}) . "\n";
    return 0;
}

sub cmd_history_list {
    my @args = @_;
    my $count = @args ? as_int($args[0], 10) : 10;
    my $entries = load_history()->{entries};
    my @shown;
    if ($count > 0 && scalar(@$entries) > $count) { @shown = @{$entries}[-$count .. -1]; }
    else { @shown = @$entries; }
    for my $entry (@shown) {
        print join("\t", one_line($entry->{time}), $entry->{intent},
            one_line($entry->{user}), one_line($entry->{ai})) . "\n";
    }
    return 0;
}

sub cmd_history_count { print scalar(@{load_history()->{entries}}) . "\n"; return 0; }

my @PROFILE_FIELDS = qw(name title rank xp messages stress study goal created updated last_seen);

sub print_profile {
    my ($profile) = @_;
    for my $key (@PROFILE_FIELDS) {
        print "$key=" . one_line($profile->{$key}) . "\n";
    }
}

sub cmd_profile_get {
    my @args = @_;
    my $profile = load_profile();
    if (@args) {
        my $key = one_line($args[0]);
        if (!grep { $_ eq $key } @PROFILE_FIELDS) {
            print STDERR "[storage] error: unknown profile field $key\n";
            return 2;
        }
        print one_line($profile->{$key}) . "\n";
    } else { print_profile($profile); }
    return 0;
}

sub cmd_profile_bump {
    my @args = @_;
    my $xp_gain = @args ? as_int($args[0], 0) : 0;
    my $stress_gain = @args > 1 ? as_int($args[1], 0) : 0;
    $xp_gain = 0 if $xp_gain < 0;
    $stress_gain = 0 if $stress_gain < 0;
    my $profile = load_profile();
    my $old_rank = $profile->{rank};
    $profile->{xp} = as_int($profile->{xp}, 0) + $xp_gain;
    $profile->{messages} = as_int($profile->{messages}, 0) + 1;
    $profile->{stress} = as_int($profile->{stress}, 0) + $stress_gain;
    my $ranks = ranks();
    $profile->{rank} = rank_for_xp($profile->{xp}, $ranks);
    $profile->{updated} = $profile->{last_seen} = now_string();
    atomic_write(path_for('profile.json'), $profile);
    my $info = rank_info($profile->{xp}, $ranks);
    my $promoted = $profile->{rank} ne $old_rank ? 1 : 0;
    print "rank=$profile->{rank}\n";
    print "old_rank=$old_rank\n";
    print "promoted=$promoted\n";
    print "xp=$profile->{xp}\n";
    print "next_rank=$info->{next_rank}\n";
    print "next_xp=$info->{next_xp}\n";
    return 0;
}

sub cmd_profile_set {
    my @args = @_;
    if (@args < 2) { print STDERR "[storage] error: profile-set needs field and value\n"; return 2; }
    my $key = one_line($args[0]);
    if ($key !~ /^(name|title|study|goal)$/) {
        print STDERR "[storage] error: profile-set only accepts name, title, study or goal\n";
        return 2;
    }
    my $profile = load_profile();
    my $value = one_line($args[1]);
    $profile->{$key} = $value if length($value);
    $profile->{updated} = $profile->{last_seen} = now_string();
    atomic_write(path_for('profile.json'), $profile);
    print_profile($profile);
    return 0;
}

sub cmd_rank_info {
    my @args = @_;
    my $xp = @args ? as_int($args[0], 0) : 0;
    $xp = 0 if $xp < 0;
    my $info = rank_info($xp, ranks());
    for my $key (qw(rank next_rank next_xp remaining progress index total at_max)) {
        print "$key=$info->{$key}\n";
    }
    return 0;
}

sub cmd_status {
    my $profile = load_profile();
    my $info = rank_info(as_int($profile->{xp}, 0), ranks());
    print_profile($profile);
    for my $key (qw(next_rank next_xp remaining progress at_max)) {
        print "$key=$info->{$key}\n";
    }
    print 'memory=' . scalar(@{load_memory()->{facts}}) . "\n";
    print 'history=' . scalar(@{load_history()->{entries}}) . "\n";
    return 0;
}

sub cmd_config_get {
    my @args = @_;
    my $config = load_config();
    if (@args) {
        my $key = one_line($args[0]);
        if (!exists $config->{$key}) {
            print STDERR "[storage] error: unknown config key $key\n";
            return 2;
        }
        my $value = $config->{$key};
        my $out = defined($value) ? one_line($value) : '';
        print $out . "\n";
    } else {
        for my $key (sort keys %$config) {
            my $value = $config->{$key};
            print "$key=" . one_line($value) . "\n";
        }
    }
    return 0;
}

sub cmd_config_set {
    my @args = @_;
    if (@args < 2) { print STDERR "[storage] error: config-set needs key and value\n"; return 2; }
    my ($key, $raw) = (one_line($args[0]), $args[1]);
    if (!exists $DEFAULT_CONFIG{$key}) {
        print STDERR "[storage] error: unknown config key $key\n";
        return 2;
    }
    my $config = load_config();
    if ($key =~ /^(history_limit|memory_limit|llm_timeout)$/) {
        if ("$raw" !~ /^\d+$/) {
            print STDERR "[storage] error: $key must be an integer\n";
            return 2;
        }
        $config->{$key} = int($raw);
    } elsif ($key eq 'llm_enabled') {
        $config->{$key} = ("$raw" =~ /^(1|true|yes|on)$/i) ? 1 : 0;
    } else {
        $config->{$key} = one_line($raw);
    }
    atomic_write(path_for('config.json'), $config);
    print "$key=" . one_line($config->{$key}) . "\n";
    return 0;
}

sub cmd_json_escape {
    my @args = @_;
    my $text = @args ? $args[0] : do { local $/; <STDIN> };
    $text = '' unless defined $text;
    if (!utf8::is_utf8($text)) { eval { $text = decode('UTF-8', $text) }; }
    print $JSON->encode($text) . "\n";
    return 0;
}

sub cmd_llm_parse {
    my $raw = do { local $/; <STDIN> };
    my $data = eval { decode_json($raw) };
    if (ref($data) ne 'HASH') {
        print STDERR "[storage] error: invalid LLM JSON\n";
        return 1;
    }
    my @candidates;
    if (ref($data->{choices}) eq 'ARRAY' && @{$data->{choices}}) {
        my $first = $data->{choices}[0];
        if (ref($first) eq 'HASH') {
            push @candidates, $first->{message}{content} if ref($first->{message}) eq 'HASH';
            push @candidates, $first->{text};
        }
    }
    push @candidates, $data->{response}, $data->{content};
    push @candidates, $data->{message}{content} if ref($data->{message}) eq 'HASH';
    for my $value (@candidates) {
        next unless defined($value) && !ref($value);
        my $text = "$value";
        $text =~ s/^\s+|\s+$//g;
        if (length($text)) { print "$text\n"; return 0; }
    }
    print STDERR "[storage] error: no assistant text in LLM response\n";
    return 1;
}

sub cmd_memory_reset {
    my $data = load_memory();
    my $removed = scalar(@{$data->{facts}});
    atomic_write(path_for('memory.json'), default_memory());
    print "removed=$removed count=0\n";
    return 0;
}

sub cmd_history_reset {
    my $data = load_history();
    my $removed = scalar(@{$data->{entries}});
    atomic_write(path_for('history.json'), default_history());
    print "removed=$removed count=0\n";
    return 0;
}

sub cmd_profile_reset {
    my $old = load_profile();
    my $data = default_profile();
    for my $key (qw(name title study goal)) {
        my $value = one_line($old->{$key});
        $data->{$key} = $value if length($value);
    }
    $data->{rank} = rank_for_xp(0, ranks());
    atomic_write(path_for('profile.json'), $data);
    print_profile($data);
    return 0;
}

sub cmd_reset {
    cmd_memory_reset();
    cmd_history_reset();
    cmd_profile_reset();
    return 0;
}

my %COMMANDS = (
    'init' => \&cmd_init,
    'profile-get' => \&cmd_profile_get,
    'profile-bump' => \&cmd_profile_bump,
    'profile-set' => \&cmd_profile_set,
    'memory-add' => \&cmd_memory_add,
    'memory-list' => \&cmd_memory_list,
    'memory-count' => \&cmd_memory_count,
    'memory-forget' => \&cmd_memory_forget,
    'memory-reset' => \&cmd_memory_reset,
    'history-reset' => \&cmd_history_reset,
    'profile-reset' => \&cmd_profile_reset,
    'reset' => \&cmd_reset,
    'memory-search' => \&cmd_memory_search,
    'history-add' => \&cmd_history_add,
    'history-list' => \&cmd_history_list,
    'history-count' => \&cmd_history_count,
    'rank-info' => \&cmd_rank_info,
    'status' => \&cmd_status,
    'config-get' => \&cmd_config_get,
    'config-set' => \&cmd_config_set,
    'json-escape' => \&cmd_json_escape,
    'llm-parse' => \&cmd_llm_parse,
);

my $command = shift @ARGV;
if (!defined($command) || $command eq '-h' || $command eq '--help') {
    print 'usage: storage.pl <' . join('|', sort keys %COMMANDS) . ">\n";
    exit(defined($command) ? 0 : 2);
}
my $handler = $COMMANDS{$command};
if (!$handler) {
    print STDERR "[storage] error: unknown command $command\n";
    exit(2);
}
my $result = eval { $handler->(@ARGV) };
if ($@) {
    my $error = $@;
    $error =~ s/\s+$//;
    print STDERR "[storage] error: $error\n";
    exit(1);
}
exit(defined($result) ? $result : 0);



