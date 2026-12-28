#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import linux_desktop as desktop


ROOT = Path(__file__).resolve().parent.parent


class DesktopTests(unittest.TestCase):
    def setUp(self):
        tests = Path(os.environ.get('EASYREADER_TEST_TMP', ROOT / '.ai/desktop-tests'))
        tests.mkdir(parents=True, exist_ok=True)
        temporary = tempfile.TemporaryDirectory(dir=tests)
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.home = self.root / 'home'
        self.home.mkdir()
        mocks = contextlib.ExitStack()
        self.addCleanup(mocks.close)
        mocks.enter_context(patch.dict(
            os.environ, HOME=str(self.home), XDG_CONFIG_HOME=str(self.home / 'config'),
        ))
        mocks.enter_context(patch.object(desktop, 'ROOT', self.root))
        self.notify = mocks.enter_context(patch.object(desktop, 'notify'))
        self.state = self.root / '.ai/desktop'
        self.sdk = {'frameworkVersion': 'test', 'engineRevision': 'a'}
        self.flutter = self.root / 'flutter'
        self.builds = 0

        for name in desktop.REQUIRED_INPUTS:
            self.write(name, 'initial')
        self.main_dart = self.root / 'app/lib/main.dart'
        self.git('init', '-q')
        self.git('add', '--', *desktop.REQUIRED_INPUTS)
        self.commit()

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8')
        return path

    def git(self, *args):
        subprocess.run(['git', '-C', str(self.root), *args], check=True, stdout=subprocess.DEVNULL)

    def commit(self):
        self.git('-c', 'user.name=Launcher Test', '-c', 'user.email=launcher@example.invalid',
                 'commit', '-qm', 'Test snapshot', '--allow-empty')

    def change_main(self, text):
        self.main_dart.write_text(text, encoding='utf-8')
        self.git('add', '--', 'app/lib/main.dart')
        self.commit()

    def build(self, state, files, flutter, env):
        self.builds += 1
        bundle = state / 'test-bundle'
        for name in desktop.BUNDLE_FILES:
            path = bundle / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.touch()
        executable = bundle / desktop.BINARY
        executable.write_bytes(files['app/lib/main.dart'][1])
        executable.chmod(0o755)
        shutil.copyfile(ROOT / 'app/linux' / Path(desktop.DESKTOP).name, bundle / desktop.DESKTOP)
        (bundle / desktop.ICON).write_bytes(files[desktop.BRANDING][1])
        return bundle

    def current(self):
        with patch.object(desktop, 'build_snapshot', self.build):
            return desktop.ensure_current(self.root, self.state, self.flutter, self.sdk, {})

    def test_only_committed_content_rebuilds(self):
        first = self.current()
        stat = self.main_dart.stat()
        self.main_dart.write_text('changed', encoding='utf-8')
        os.utime(self.main_dart, ns=(stat.st_atime_ns, stat.st_mtime_ns))
        self.write(desktop.LAUNCHER, 'working tree edit')
        self.write('app/lib/untracked.dart', 'untracked')
        self.assertEqual(self.current(), first)
        self.git('add', '--', 'app/lib/main.dart')
        self.assertEqual(self.current(), first)
        self.commit()
        second = self.current()
        self.assertNotEqual(second, first)
        self.assertEqual(first.read_text(encoding='utf-8'), 'initial')
        self.assertEqual(second.read_text(encoding='utf-8'), 'changed')
        self.assertEqual((self.state / 'current').resolve(), second.parent)
        self.commit()
        self.assertEqual(self.current(), second)
        self.assertEqual(self.builds, 2)

    def test_builds_a_locked_release(self):
        commands = []

        def run(command, cwd, **_):
            commands.append(command)
            if 'build' in command:
                for name in desktop.BUNDLE_FILES:
                    path = cwd / 'build/linux/x64/release/bundle' / name
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.touch()

        files = desktop.source_snapshot(self.root)
        self.state.mkdir(parents=True)
        with (
            patch.object(desktop, 'with_build_tools', side_effect=lambda env: env),
            patch.object(desktop.subprocess, 'run', run),
        ):
            bundle = desktop.build_snapshot(
                self.state, files, self.flutter, {},
            )
        self.assertEqual(bundle, self.state / 'source/app/build/linux/x64/release/bundle')
        self.assertEqual(commands[-1], [
            str(self.flutter), *desktop.FLUTTER_FLAGS, 'build', 'linux', '--release', '--no-pub',
        ])

    def test_added_deleted_files_and_sdk_changes_rebuild(self):
        first = self.current()
        self.write('app/lib/extra.dart', 'new file')
        self.git('add', '--', 'app/lib/extra.dart')
        self.commit()
        self.assertNotEqual(self.current(), first)
        self.git('rm', '--', 'app/lib/extra.dart')
        self.commit()
        self.assertEqual(self.current(), first)
        self.sdk['engineRevision'] = 'b'
        self.assertNotEqual(self.current(), first)
        self.assertEqual(self.builds, 3)

    def test_a_commit_during_build_is_built_before_activation(self):
        def changing_build(*args):
            result = self.build(*args)
            if self.builds == 1:
                self.change_main('newest')
            return result

        with patch.object(desktop, 'build_snapshot', changing_build):
            binary = desktop.ensure_current(self.root, self.state, self.flutter, self.sdk, {})
        self.assertEqual(self.builds, 2)
        self.assertEqual(binary.read_text(encoding='utf-8'), 'newest')
        self.assertEqual(list((self.state / 'releases').iterdir()), [binary.parent])

    def test_private_files_outside_inputs_are_excluded(self):
        for name in ('private/secrets.env', '.ai/draft.dart', 'app/test/example.dart'):
            self.write(name, 'PRIVATE')
            self.git('add', '--', name)
        self.commit()
        files = desktop.source_snapshot(self.root)
        self.assertFalse(any(data == b'PRIVATE' for _, data in files.values()))

    def test_private_path_inside_inputs_is_rejected(self):
        name = 'app/assets/private/secrets.env'
        self.write(name, 'PRIVATE')
        self.git('add', '--', name)
        self.commit()
        with self.assertRaisesRegex(RuntimeError, 'Disallowed path'):
            desktop.source_snapshot(self.root)

    def test_committed_symlinks_are_rejected(self):
        link = 'app/lib/link.dart'
        (self.root / link).symlink_to('../../private/secrets.env')
        self.git('add', '--', link)
        self.commit()
        with self.assertRaisesRegex(RuntimeError, 'regular files'):
            desktop.source_snapshot(self.root)

    def test_a_release_missing_a_bundle_file_is_not_ready(self):
        release = self.current().parent
        self.assertTrue(desktop.release_ready(release))
        (release / desktop.ICON).unlink()
        self.assertEqual(desktop.missing_bundle_file(release), desktop.ICON)
        self.assertFalse(desktop.release_ready(release))

    def test_build_failure_launches_last_good_binary(self):
        first = self.current()
        self.change_main('broken')
        with (
            patch.object(desktop, 'find_sdk', return_value=(self.flutter, self.sdk)),
            patch.object(desktop, 'with_build_tools', side_effect=RuntimeError('Build tools missing')),
            patch.object(desktop.os, 'execv') as execute,
            contextlib.redirect_stderr(io.StringIO()),
        ):
            self.assertEqual(desktop.main([]), 0)
        execute.assert_called_once_with(first, [str(first)])
        self.assertEqual((self.state / 'current').resolve(), first.parent)
        self.assertIn('Build tools missing', (self.state / 'build.log').read_text(encoding='utf-8'))
        self.assertIn(str(self.state / 'build.log'), self.notify.call_args.args[0])
        self.assertEqual(self.notify.call_args.kwargs, {'error': True})

    def test_build_failure_without_release_returns_error(self):
        with (
            patch.object(desktop, 'find_sdk', return_value=(self.flutter, self.sdk)),
            patch.object(desktop, 'with_build_tools', side_effect=RuntimeError('Build tools missing')),
            patch.object(desktop.os, 'execv') as execute,
            contextlib.redirect_stderr(io.StringIO()),
        ):
            self.assertEqual(desktop.main([]), 1)
        execute.assert_not_called()
        self.assertFalse((self.state / 'current').is_symlink())

    def test_shell_path_and_newest_usable_android_build_tools(self):
        system = self.home / 'bin'
        self.tool(system, 'cmake')
        sdk = self.home / 'Android/Sdk/cmake'
        for version in ('3.9.0', '3.22.1'):
            self.tool(sdk / version / 'bin', 'ninja')
        (sdk / '4.0.0/bin').mkdir(parents=True)
        env = {'PATH': str(system)}
        expected = os.pathsep.join((str(sdk / '3.22.1/bin'), str(system)))
        self.assertEqual(desktop.with_build_tools(env)['PATH'], expected)
        self.tool(system, 'ninja')
        self.assertEqual(desktop.with_build_tools(env), env)

    def tool(self, directory, name):
        directory.mkdir(parents=True, exist_ok=True)
        path = directory / name
        path.touch()
        path.chmod(0o755)

    def test_missing_build_tools_suggest_arch_packages(self):
        with self.assertRaisesRegex(RuntimeError, 'sudo pacman -S cmake ninja'):
            desktop.with_build_tools({'PATH': str(self.home / 'empty')})

    def test_a_book_path_is_forwarded_unchanged(self):
        first = self.current()
        with (
            patch.object(desktop, 'find_sdk', return_value=(self.flutter, self.sdk)),
            patch.object(desktop.os, 'execv') as execute,
        ):
            self.assertEqual(desktop.main(['--', 'Čtení 2.epub']), 0)
        execute.assert_called_once_with(first, [str(first), 'Čtení 2.epub'])

    def test_pruning_keeps_three_newest_and_current(self):
        releases = [self.current().parent]
        for value in ('second', 'third'):
            self.change_main(value)
            releases.append(self.current().parent)
        newest = releases[0].parent / ('a' * 64)
        shutil.copytree(releases[-1], newest)
        for index, release in enumerate([*releases, newest], 1):
            os.utime(release, (index, index))
        desktop.activate(self.state, releases[0])
        self.assertTrue(all(release.exists() for release in [*releases, newest]))
        self.current()
        self.assertFalse(releases[0].exists())
        self.assertTrue(all(release.exists() for release in [*releases[1:], newest]))

    def test_pruning_keeps_a_release_that_an_open_window_holds(self):
        first = self.current()
        lease = desktop.hold(first.parent)
        self.addCleanup(lambda: self.close_descriptor(lease))
        os.utime(first.parent, (1, 1))
        for value in ('second', 'third', 'fourth'):
            self.change_main(value)
            self.current()
        self.assertTrue(first.exists())
        os.close(lease)
        self.change_main('fifth')
        self.current()
        self.assertFalse(first.exists())

    @staticmethod
    def close_descriptor(descriptor):
        with contextlib.suppress(OSError):
            os.close(descriptor)

    def test_status_checks_the_build_without_installing_or_launching(self):
        self.current()
        with (
            patch.object(desktop, 'find_sdk', return_value=(self.flutter, self.sdk)),
            patch.object(desktop, 'ensure_current') as build,
            patch.object(desktop, 'install') as install,
            patch.object(desktop, 'launch') as launch,
            contextlib.redirect_stdout(io.StringIO()) as output,
        ):
            self.assertEqual(desktop.main(['--status']), 0)
        status = json.loads(output.getvalue())
        self.assertTrue(status['current'])
        for action in (build, install, launch):
            action.assert_not_called()

    def test_build_only_prints_release_path(self):
        first = self.current()
        with (
            patch.object(desktop, 'find_sdk', return_value=(self.flutter, self.sdk)),
            patch.object(desktop, 'install') as install,
            patch.object(desktop, 'launch') as launch,
            contextlib.redirect_stdout(io.StringIO()) as output,
        ):
            self.assertEqual(desktop.main(['--build-only']), 0)
        self.assertEqual(output.getvalue().strip(), str(first))
        install.assert_not_called()
        launch.assert_not_called()

    def test_incomplete_running_release_is_not_removed(self):
        first = self.current()
        lease = desktop.hold(first.parent)
        self.addCleanup(lambda: self.close_descriptor(lease))
        (first.parent / desktop.ICON).unlink()
        with self.assertRaisesRegex(RuntimeError, 'still running'):
            self.current()
        self.assertTrue(first.is_file())

    def test_install_writes_desktop_entry_and_icon_in_temporary_prefix(self):
        release = self.current().parent
        prefix = self.home / 'local install'
        launcher = prefix / 'bin/easyreader'
        with patch.object(desktop.shutil, 'which', side_effect=lambda cmd: cmd), patch.object(
            desktop.subprocess, 'run',
        ) as run:
            entry = desktop.install(self.root, prefix, release)
        self.assertEqual(entry, prefix / desktop.DESKTOP)
        self.assertEqual(launcher.readlink(), self.root / desktop.LAUNCHER)
        self.assertEqual((prefix / desktop.ICON).read_bytes(), (release / desktop.ICON).read_bytes())
        self.assertFalse((prefix / 'share/mime').exists())
        self.assertFalse((self.home / 'config/mimeapps.list').exists())
        self.assertFalse((self.home / 'config/autostart').exists())
        self.assertEqual([call.args[0] for call in run.call_args_list], [
            ['desktop-file-validate', str(entry)],
            ['update-desktop-database', str(entry.parent)],
        ])
        self.assertEqual(entry.read_text(encoding='utf-8').splitlines(), [
            '[Desktop Entry]', 'Type=Application', 'Name=EasyReader',
            'Comment=Read EPUB books',
            'Comment[cs]=Čtení knih EPUB',
            f'Exec="{launcher}" %f', f'TryExec={launcher}',
            'MimeType=application/epub+zip;', 'Icon=one.jiri.easyreader', 'Terminal=false',
            'Categories=Office;Viewer;', 'Keywords=EPUB;book;reader;knihy;čtečka;',
            'StartupNotify=false', 'StartupWMClass=one.jiri.easyreader',
        ])
        if executable := shutil.which('desktop-file-validate'):
            subprocess.run([executable, str(entry)], check=True)
        launcher.unlink()
        launcher.write_text('other app', encoding='utf-8')
        with self.assertRaisesRegex(RuntimeError, 'another installation'):
            desktop.install(self.root, prefix, release)


if __name__ == '__main__':
    unittest.main()
