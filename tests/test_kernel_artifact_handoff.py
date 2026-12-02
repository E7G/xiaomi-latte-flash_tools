"""Actual artifact resolver and shell-prefix tests; no NBD/image/device access.

Small source-CI archives are synthetic. A separate delivery receipt exercises
the completed real 7.2 build's packaging tail and independent binary package.
"""
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO / 'scripts'))
import resolve_kernel_artifact as resolver
from stage_kernel_support import PAYLOAD, MANIFEST


@unittest.skipUnless(shutil.which('zstd'), 'zstd required')
class ArtifactTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='mipad2-artifact-')
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.commit = 'a' * 40
        self.base = 'linux-latte-integrated-7-2'
        self.release = '7.2.0-mipad2-integrated-r1'
        self.version = self.release.replace('-', '_') + '.r20261023000000.g' + self.commit[:12] + '-1'
        image = bytearray(1024)
        image[0x202:0x206] = b'HdrS'
        struct.pack_into('<H', image, 0x20e, 0x80)
        banner = (self.release + ' (fixture)\0').encode()
        image[0x280:0x280+len(banner)] = banner
        prefix = 'usr/lib/modules/' + self.release
        doc = 'usr/share/doc/' + self.base
        self.files = {
            '.PKGINFO': ('pkgname = '+self.base+'\npkgbase = '+self.base+'\npkgver = '+self.version+'\narch = x86_64\n').encode(),
            prefix+'/vmlinuz': bytes(image), prefix+'/pkgbase': (self.base+'\n').encode(),
            prefix+'/config': b'CONFIG_LOCALVERSION="-mipad2-integrated"\n',
            doc+'/source-commit': (self.commit+'\n').encode(),
            doc+'/kernel-release': (self.release+'\n').encode(),
        }
        for name, destination, _ in PAYLOAD:
            self.files[destination] = ('fixture '+name).encode()
        self.files[MANIFEST] = json.dumps(dict(schema=1, files={
            dest: dict(sha256=hashlib.sha256(self.files[dest]).hexdigest(), mode=oct(mode))
            for _, dest, mode in PAYLOAD})).encode()
        self.package = self.root / (self.base+'-'+self.version+'-x86_64.pkg.tar.zst')
        self.manifest = self.root/'kernel-artifact.json'

    def select_identity(self, release, base=None):
        base = base or self.base
        version = release.replace('-', '_') + '.r20261023000000.g' + self.commit[:12] + '-1'
        changes = [(self.release, release), (self.version, version), (self.base, base)]
        for old, new in changes:
            self.files = {k.replace(old, new): v.replace(old.encode(), new.encode())
                          for k, v in self.files.items()}
        self.release, self.version, self.base = release, version, base
        self.package = self.root / f'{base}-{version}-x86_64.pkg.tar.zst'

    def pack(self, extra=()):
        archive = io.BytesIO()
        modes = {dest: mode for _, dest, mode in PAYLOAD}
        with tarfile.open(fileobj=archive, mode='w') as tar:
            for name, data in [*self.files.items(), *extra]:
                entry = tarfile.TarInfo(name); entry.size = len(data); entry.mode = modes.get(name, 0o644)
                tar.addfile(entry, io.BytesIO(data))
        self.package.write_bytes(subprocess.check_output(['zstd','-q','-c'], input=archive.getvalue()))
        self.pin = hashlib.sha256(self.package.read_bytes()).hexdigest()

    def record(self):
        self.pack()
        record = resolver.inspect(self.package, self.pin, self.commit)
        self.manifest.write_text(json.dumps(record))
        return record

    def test_valid_complete_source_ci(self):
        self.record()
        result = resolver.verify(self.manifest, None, self.commit, self.pin)
        self.assertEqual(result['package_format'], 'source-ci')
        self.assertEqual(result['kernelrelease'], self.release)
        self.assertFalse(result['image_or_device_touched'])

    def test_stable_7215_source_to_rootfs_boundary(self):
        self.select_identity('7.2.15-mipad2-integrated-r3')
        env=self.prepare_shell()
        env['EXPECTED_KERNEL_FAMILY']='7.2'
        result=self.dnx(env)
        self.assertEqual(result.returncode,91,result.stderr)
        info=json.loads(self.manifest.read_text())
        self.assertEqual(info['kernelrelease'],self.release)
        self.assertTrue((self.root/'rootfs-validated').exists())

    def test_external_family_pin_rejects_other_source_before_image_copy(self):
        self.select_identity('6.14.0-mipad2-cachyos','linux-latte-cachyos')
        env=self.prepare_shell()
        self.assertEqual(resolver.verify(self.manifest,None,self.commit,self.pin)['kernelrelease'],self.release)
        env['EXPECTED_KERNEL_FAMILY']='7.2'
        result=self.dnx(env)
        self.assertNotEqual(result.returncode,91)
        self.assertIn('Artifact kernel family',result.stderr)
        self.assertFalse((self.root/'device_files').exists())
        self.assertFalse((self.root/'rootfs-validated').exists())

    def test_direct_rootfs_rejects_family_pin_before_nbd(self):
        self.select_identity('6.14.0-mipad2-cachyos','linux-latte-cachyos')
        env=self.prepare_shell()
        env.update(KERNEL_PACKAGE=str(self.package),KERNEL_ARTIFACT_MANIFEST=str(self.manifest),
                   EXPECTED_KERNEL_FAMILY='7.2')
        result=subprocess.run(['bash','build_rootfs.sh'],cwd=self.root,env=env,
                              capture_output=True,text=True)
        self.assertNotEqual(result.returncode,91)
        self.assertIn('Artifact kernel family',result.stderr)
        self.assertFalse((self.root/'rootfs-validated').exists())

    def test_source_release_banner_and_pkgver_patchlevel_cannot_disagree(self):
        self.select_identity('7.2.15-mipad2-integrated-r3')
        self.files['.PKGINFO']=self.files['.PKGINFO'].replace(b'7.2.15_mipad2',b'7.2.0_mipad2')
        self.package=self.package.with_name(self.package.name.replace('7.2.15_mipad2','7.2.0_mipad2'))
        self.pack()
        with self.assertRaisesRegex(ValueError, 'version/commit'):
            resolver.inspect(self.package,self.pin,self.commit)

    def test_wrong_digest(self):
        self.pack()
        with self.assertRaisesRegex(ValueError, 'digest'):
            resolver.inspect(self.package, '0'*64, self.commit)

    def test_wrong_source(self):
        self.pack()
        with self.assertRaisesRegex(ValueError, 'Source pin'):
            resolver.inspect(self.package, self.pin, 'b'*40)

    def test_missing_full_source_pin(self):
        self.pack()
        with self.assertRaisesRegex(ValueError, 'full source'):
            resolver.inspect(self.package, self.pin, self.commit[:12])

    def test_package_filename_is_not_authority(self):
        self.pack(); renamed=self.package.with_name('wrong.pkg.tar.zst'); self.package.rename(renamed)
        with self.assertRaisesRegex(ValueError, 'filename'):
            resolver.inspect(renamed, self.pin, self.commit)

    def test_source_commit_version_binding(self):
        self.files['.PKGINFO']=self.files['.PKGINFO'].replace(b'.gaaaaaaaaaaaa', b'.gbbbbbbbbbbbb')
        self.package=self.package.with_name(self.package.name.replace('.gaaaaaaaaaaaa','.gbbbbbbbbbbbb'))
        self.pack()
        with self.assertRaisesRegex(ValueError, 'version/commit'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_wrong_family(self):
        key='usr/lib/modules/'+self.release+'/pkgbase'; self.files[key]=b'linux-latte-integrated\n'
        self.pack()
        with self.assertRaisesRegex(ValueError, 'package base'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_corrupt_bzimage(self):
        self.files['usr/lib/modules/'+self.release+'/vmlinuz']=b'not a kernel'
        self.pack()
        with self.assertRaisesRegex(ValueError, 'bzImage'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_missing_source_config(self):
        del self.files['usr/lib/modules/'+self.release+'/config'];self.pack()
        with self.assertRaisesRegex(ValueError, 'config'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_mutated_support_bytes(self):
        self.files[PAYLOAD[-1][1]]=b'changed';self.pack()
        with self.assertRaisesRegex(ValueError, 'support payload mismatch'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_empty_support_manifest(self):
        self.files[MANIFEST]=b'{"schema":1,"files":{}}';self.pack()
        with self.assertRaisesRegex(ValueError, 'Incomplete'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_install_script_rejected(self):
        self.files['.INSTALL']=b'echo unexpected';self.pack()
        with self.assertRaisesRegex(ValueError, 'install scripts'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_duplicate_archive_entry(self):
        self.pack([('.PKGINFO', self.files['.PKGINFO'])])
        with self.assertRaisesRegex(ValueError, 'duplicate'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_traversal_entry(self):
        self.pack([('../outside', b'x')])
        with self.assertRaisesRegex(ValueError, 'Unsafe'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_private_key_entry(self):
        self.pack([('usr/share/MOK.key', b'fixture')])
        with self.assertRaisesRegex(ValueError, 'Private'):
            resolver.inspect(self.package, self.pin, self.commit)

    def test_duplicate_manifest_json(self):
        self.record();self.manifest.write_text('{"schema":1,"schema":1}')
        with self.assertRaisesRegex(ValueError, 'Duplicate JSON'):
            resolver.verify(self.manifest,None,self.commit,self.pin)

    def test_manifest_wrong_job_pin(self):
        self.record()
        with self.assertRaisesRegex(ValueError, 'job pin'):
            resolver.verify(self.manifest,None,self.commit,'0'*64)

    def test_manifest_altered_identity(self):
        row=self.record();row['pkgbase']='linux-latte-integrated';self.manifest.write_text(json.dumps(row))
        with self.assertRaisesRegex(ValueError, 'metadata mismatch'):
            resolver.verify(self.manifest,None,self.commit,self.pin)

    def test_manifest_unsafe_filename(self):
        row=self.record();row['filename']='../'+row['filename'];self.manifest.write_text(json.dumps(row))
        with self.assertRaisesRegex(ValueError, 'Unsafe manifest'):
            resolver.verify(self.manifest,None,self.commit,self.pin)

    def test_symlink_package(self):
        self.record();target=self.root/'target';self.package.rename(target);self.package.symlink_to(target)
        with self.assertRaisesRegex(ValueError, 'Regular artifact'):
            resolver.verify(self.manifest,None,self.commit,self.pin)

    def test_symlink_manifest(self):
        self.record();target=self.root/'target';self.manifest.rename(target);self.manifest.symlink_to(target)
        with self.assertRaisesRegex(ValueError, 'Regular artifact manifest'):
            resolver.verify(self.manifest,None,self.commit,self.pin)

    def test_support_manifest_mode_mismatch(self):
        row=json.loads(self.files[MANIFEST]);row['files'][PAYLOAD[0][1]]['mode']='0o755'
        self.files[MANIFEST]=json.dumps(row).encode();self.pack()
        with self.assertRaisesRegex(ValueError, 'mode mismatch'):
            resolver.inspect(self.package,self.pin,self.commit)

    def test_unsupported_future_release(self):
        prefix='usr/lib/modules/'+self.release
        for name in list(self.files):
            if name.startswith(prefix):
                self.files[name.replace(self.release,'7.3.0-mipad2-integrated-r1')]=self.files.pop(name)
        self.pack()
        with self.assertRaisesRegex(ValueError, 'family'):
            resolver.inspect(self.package,self.pin,self.commit)

    def test_workflow_pins_both_consumers_before_nbd(self):
        # Inspect the actual YAML, not a hand-rewritten workflow fixture.
        import yaml
        workflow=yaml.safe_load((REPO/'.github/workflows/build-dnx.yml').read_text())
        jobs=workflow['jobs'];steps=jobs['dnx']['steps']
        self.assertEqual(jobs['dnx']['needs'],'kernel')
        self.assertEqual(jobs['kernel']['outputs']['sha256'],'${{ steps.kernel-artifact.outputs.sha256 }}')
        guard=next(i for i,x in enumerate(steps) if x.get('name')=='Verify downloaded kernel before loading NBD')
        fastboot=next(i for i,x in enumerate(steps) if x.get('name')=='Download and verify the pinned Windows Platform-Tools')
        nbd=next(i for i,x in enumerate(steps) if x.get('name')=='Prepare NBD devices')
        build=next(x for x in steps if x.get('name')=='Build rootfs and one-click package')
        self.assertLess(guard,fastboot)
        self.assertLess(fastboot,nbd)
        self.assertIn('fetch_windows_platform_tools.sh --fetch',steps[fastboot]['run'])
        self.assertEqual(workflow['env']['EXPECTED_KERNEL_FAMILY'],'7.2')
        self.assertIn('--require-family "$EXPECTED_KERNEL_FAMILY"',steps[guard]['run'])
        self.assertIn('-e EXPECTED_KERNEL_FAMILY',build['run'])
        source=next(x for x in jobs['kernel']['steps'] if x.get('id')=='kernel-source')
        inputs=workflow.get('on', workflow.get(True))['workflow_dispatch']['inputs']
        self.assertFalse(inputs['kernel_commit']['required'])
        self.assertEqual(inputs['kernel_profile']['default'], 'r32')
        self.assertIn('select_mipad2_image_kernel.py', source['run'])
        self.assertIn('ghapi "actions/runs/$run"', source['run'])
        self.assertIn('.head_sha == $commit', source['run'])
        self.assertIn('.conclusion == "success"', source['run'])
        self.assertEqual(steps[guard]['env']['EXPECTED_KERNEL_RELEASE'],
                         '$'+'{{ needs.kernel.outputs.kernelrelease }}')
        self.assertIn('jq -er .kernelrelease',steps[guard]['run'])
        self.assertIn('ghapi "commits/$commit"', source['run'])
        self.assertNotIn('git/ref/heads/', source['run'])
        sdk=next(x for x in jobs['kernel']['steps'] if 'pinned Arch SDK' in x.get('name',''))
        self.assertRegex(workflow['env']['ARCH_BUILD_IMAGE'], r'@sha256:[0-9a-f]{64}$')
        self.assertEqual(workflow['env']['ARCH_KERNEL_ARCHIVE'], '2026/11/25')
        self.assertIn('-e ARCH_KERNEL_ARCHIVE', sdk['run'])
        self.assertIn('archive.archlinux.org/repos/%s/', sdk['run'])
        self.assertIn('"$ARCH_BUILD_IMAGE"', sdk['run'])
        self.assertIn('kernel-output/kernel-sdk-packages.txt', sdk['run'])
        self.assertFalse(any('actions/cache' in step.get('uses', '') for step in jobs['kernel']['steps']))
        self.assertIn('MIPAD2_EFI_SIGNING_KEY=/run/preview-signing/preview.key', build['run'])
        self.assertIn('target=/run/preview-signing,readonly', build['run'])
        for step in [steps[guard],build]:
            self.assertEqual(step['env']['EXPECTED_KERNEL_SHA256'],'${{ needs.kernel.outputs.sha256 }}')
            self.assertEqual(step['env']['EXPECTED_KERNEL_SOURCE_COMMIT'],'${{ needs.kernel.outputs.source_commit }}')
        verify=next(x for x in jobs['kernel']['steps'] if x.get('id')=='kernel-artifact')
        self.assertNotIn('if',verify)  # cached archives are revalidated too
        upload=next(x for x in jobs['kernel']['steps'] if x.get('name')=='Upload kernel package for DNX job')
        self.assertIn('kernel-output/kernel-artifact.json',upload['with']['path'])
        self.assertIn('kernel-output/kernel-sdk-pins.txt',upload['with']['path'])
        old=next(x for x in jobs['kernel']['steps'] if x.get('name')=='Validate the exact retained R32 producer')
        self.assertEqual(old['if'],'inputs.reuse_verified_r32_kernel')
        self.assertIn('.head_sha == $sha',old['run'])
        self.assertEqual(workflow['env']['R32_REUSE_RUN'],'46117291288')
        self.assertEqual(workflow['env']['R32_REUSE_PACKAGE_SHA256'],
                         'd7e2791f5e1d5c449213ecbe4ebd5629da4181c45e0cfddcc908b3024da40b47')
        self.assertIn('artifact_sha="$R32_REUSE_PACKAGE_SHA256"',verify['run'])
        final_gate=next(x for x in steps if x.get('name')=='Verify boot image layout')
        self.assertIn('test "$(cat "$doc/source-commit")" = "$EXPECTED_KERNEL_SOURCE_COMMIT"', final_gate['run'])
        self.assertIn('test "$(cat "$doc/kernel-release")" = "$EXPECTED_KERNEL_RELEASE"', final_gate['run'])
        for suffix in ('usb-preview-not-for-production','dnx-preview-not-for-production'):
            self.assertTrue(any(x.get('with',{}).get('name') ==
                                'mipad2-7215-'+suffix+'$'+'{{ needs.kernel.outputs.artifact_suffix }}'
                                for x in steps))
        self.assertIn('mipad2-gnome-osk-patch --verify', final_gate['run'])

    @unittest.skipUnless(shutil.which('jq'), 'jq required for the production pin step')
    def test_preview_workflow_executes_the_actual_allowlist_and_proof_gate(self):
        import yaml
        workflow=yaml.safe_load((REPO/'.github/workflows/build-dnx.yml').read_text())
        step=next(x for x in workflow['jobs']['kernel']['steps'] if x.get('id')=='kernel-source')
        stub=r'''
curl() {
    local url="${@: -1}" requested="${@: -1}"
    printf '%s\n' "$url" >> "$TRACE_PATH"
    case "$url" in
      */actions/runs/*)
        jq -cn --arg commit "$FAKE_PROOF_SHA" --arg state "$FAKE_PROOF_STATE" \
          '{head_sha:$commit,path:".github/workflows/mipad2-72-release-config.yml",
            status:"completed",conclusion:$state}';;
      */commits/*)
        jq -cn --arg commit "${requested##*/}" \
          '{sha:$commit,commit:{committer:{date:"2026-12-01T11:14:00Z"}}}';;
      *) return 99;;
    esac
}
'''
        old='603f99209cba3fc41e697890f980f68873f94c52'
        new='d7734a959ba853ddec3e05ec93af04c2383c9a87'
        from select_mipad2_image_kernel import select
        guard = select("r34")
        guard_sha = guard["source_commit"]
        guard_runs = ["actions/runs/" + n for n in guard["qualification_runs"]]
        self.assertEqual(len(guard_runs), 2)
        sensor = select("r36")
        sensor_sha = sensor["source_commit"]
        sensor_runs = ["actions/runs/" + n for n in sensor["qualification_runs"]]
        self.assertEqual(len(sensor_runs), 2)
        cases=[
            ('r36','','false',sensor_sha,'success',sensor_sha, [*sensor_runs, 'commits/'+sensor_sha]),
            ('r36','','false',guard_sha,'success',None,sensor_runs[:1]),
            ('r36','','false',sensor_sha,'in_progress',None,sensor_runs[:1]),
            ('r36',sensor_sha,'true',sensor_sha,'success',None,[]),
            ('r34','','false',guard_sha,'success',guard_sha, [*guard_runs, 'commits/'+guard_sha]),
            ('r34','','false',new,'success',None,guard_runs[:1]),
            ('r34',guard_sha,'true',guard_sha,'success',None,[]),
            ('r32','','false',new,'success',old,['commits/'+old]),
            ('r32',old,'true',new,'success',old,['commits/'+old]),
            ('r33','','false',new,'success',new,
             ['actions/runs/46634490786','actions/runs/46755246015','commits/'+new]),
            ('r33',old,'false',new,'success',None,[]),
            ('r33',new,'true',new,'success',None,[]),
            ('r33',new,'false',old,'success',None,['actions/runs/46634490786']),
            ('r33',new,'false',new,'in_progress',None,['actions/runs/46634490786']),
        ]
        for profile,commit,reuse,proof,state,expected,urls in cases:
            with self.subTest(profile=profile, commit=commit, reuse=reuse, proof=proof, state=state):
                with tempfile.TemporaryDirectory() as tmp:
                    trace=Path(tmp)/'trace'
                    output=Path(tmp)/'output'
                    env=dict(os.environ, REQUESTED_KERNEL_PROFILE=profile,
                             REQUESTED_KERNEL_COMMIT=commit, REUSE_VERIFIED_R32_KERNEL=reuse,
                             GITHUB_OUTPUT=str(output), TRACE_PATH=str(trace), GH_TOKEN='fixture',
                             FAKE_PROOF_SHA=proof, FAKE_PROOF_STATE=state, KERNEL_REPO='E7G/linux_latte')
                    result=subprocess.run(['bash','-c',stub+'\n'+step['run']], cwd=REPO,
                                          text=True, capture_output=True,env=env)
                    host='https://api.github.com/repos/E7G/linux_latte/'
                    self.assertEqual(trace.read_text().splitlines() if trace.exists() else [],
                                     [host+item for item in urls])
                    if expected:
                        self.assertEqual(result.returncode,0,result.stderr)
                        exported=dict(line.split('=',1) for line in output.read_text().splitlines())
                        self.assertEqual(exported['commit'], expected)
                        self.assertEqual(exported['kernelrelease'],'7.2.15-mipad2-integrated-'+profile)
                        self.assertEqual(exported['artifact_suffix'], '-' + profile if profile != 'r32' else '')
                    else:
                        self.assertNotEqual(result.returncode,0)
                        self.assertFalse(output.exists())

    @unittest.skipUnless(shutil.which('jq'), 'jq required for R36 package proof validation')
    def test_retained_r36_requires_exact_completed_package_and_separate_uefi(self):
        import yaml
        workflow = yaml.safe_load((REPO / '.github/workflows/build-dnx.yml').read_text())
        steps = workflow['jobs']['kernel']['steps']
        env_pins = workflow['env']
        old = next(x for x in steps if x.get('name') == 'Validate the exact retained R36 producer and independent UEFI')
        verify = next(x for x in steps if x.get('id') == 'kernel-artifact')
        compile_step = next(x for x in steps if x.get('name') == 'Build optimized linux_latte package with the pinned Arch SDK')
        self.assertEqual(old['if'], 'inputs.reuse_verified_r36_kernel')
        self.assertIn('!inputs.reuse_verified_r36_kernel', compile_step['if'])
        self.assertIn('artifact_sha="$R36_REUSE_PACKAGE_SHA256"', verify['run'])
        self.assertEqual(env_pins['R36_REUSE_PACKAGE_SHA256'],
                         '6a348bc686ef108f5ece6699a555eb87f194e5b3bb027c1ad14474ac13a4b815')
        step_resolve = next(x for x in steps if x.get('id') == 'kernel-source')
        for profile, r32 in (('r32', 'false'), ('r34', 'false'), ('r36', 'true')):
            env = dict(os.environ, REQUESTED_KERNEL_PROFILE=profile, REUSE_VERIFIED_R32_KERNEL=r32,
                       REUSE_VERIFIED_R36_KERNEL='true', REQUESTED_KERNEL_COMMIT='')
            msg = subprocess.run(['bash', '-c', step_resolve['run']], cwd=REPO, env=env, text=True, capture_output=True)
            self.assertNotEqual(msg.returncode, 0)
            self.assertIn('Retained R36 is only available for the R36 profile', msg.stderr)
        common = dict(head_sha=env_pins['R36_REUSE_WORKFLOW_SHA'], event='workflow_dispatch', status='completed')
        producer = dict(common, path='.github/workflows/build-dnx.yml', conclusion='failure',
                        display_title='Mi Pad 2 7.2.15 r36 USB and DNX preview')
        guest = dict(common, path='.github/workflows/mipad2-72-r32-package-vm.yml', conclusion='success')
        kernel = dict(name='kernel', status='completed', conclusion='success',
                     steps=[dict(name='Upload kernel package for DNX job', conclusion='success')])
        stub = r"""
gh() {
    test "$1" == api || return 8
    case "$2" in
        */"$R36_REUSE_RUN"/jobs) printf '%s\n' "$JOBS_META" ;;
        */"$R36_REUSE_RUN") printf '%s\n' "$PRODUCER_META" ;;
        */"$R36_REUSE_UEFI_RUN") printf '%s\n' "$UEFI_META" ;;
        *) return 9 ;;
    esac
}
"""
        cases = [
            (producer, kernel, guest, True),
            (dict(producer, head_sha='0'*40), kernel, guest, False),
            (dict(producer, status='in_progress'), kernel, guest, False),
            (producer, dict(kernel, conclusion='failure'), guest, False),
            (producer, dict(kernel, steps=[]), guest, False),
            (producer, kernel, dict(guest, conclusion='failure'), False),
            (producer, kernel, dict(guest, path=producer["path"]), False),
        ]
        for i, (pm, km, vm, ok) in enumerate(cases):
            with self.subTest(case=i):
                env = dict(os.environ, **{k: str(v) for k, v in env_pins.items()},
                           GITHUB_REPOSITORY='E7G/xiaomi-latte-flash_tools', PRODUCER_META=json.dumps(pm),
                           JOBS_META=json.dumps(dict(jobs=[km])), UEFI_META=json.dumps(vm))
                result = subprocess.run(['bash', '-c', stub + '\n' + old['run']], cwd=REPO,
                                        env=env, text=True, capture_output=True)
                self.assertEqual(result.returncode == 0, ok, result.stderr)

    def prepare_shell(self):
        self.record();scripts=self.root/'scripts';scripts.mkdir();out=self.root/'kernel-output';out.mkdir()
        for name in ['resolve_kernel_artifact.py','package_integrated_kernel.py','preflight_integrated_kernel_package.py','stage_kernel_support.py','build_dnx_package.sh']:
            shutil.copyfile(REPO/'scripts'/name,scripts/name)
        # Test only the handoff in this fixture; the fetcher's pin is tested separately.
        (scripts/'fetch_windows_platform_tools.sh').write_text(
            'set -eu\ntest "$1" = --fetch\nprintf checked > platform-checked\n'
            'exit "${MOCK_PLATFORM_EXIT:-0}"\n')
        shutil.copyfile(self.package,out/self.package.name);shutil.copyfile(self.manifest,out/self.manifest.name)
        prefix=(REPO/'build_rootfs.sh').read_text().split('if [[ ! -d /sys/module/nbd ]]; then',1)[0]
        (self.root/'build_rootfs.sh').write_text(prefix+'\nprintf validated > rootfs-validated\nexit 91\n')
        env={k:v for k,v in os.environ.items() if not k.startswith(('KERNEL_','EXPECTED_KERNEL_','CAMERA_CANDIDATE_'))}
        env.pop('MOCK_PLATFORM_EXIT',None)
        env.update(EXPECTED_KERNEL_SOURCE_COMMIT=self.commit,EXPECTED_KERNEL_SHA256=self.pin,PYTHONDONTWRITEBYTECODE='1')
        return env

    def dnx(self,env):
        return subprocess.run(['bash','scripts/build_dnx_package.sh'],cwd=self.root,env=env,capture_output=True,text=True,timeout=20)

    def test_actual_dnx_and_rootfs_prefix_reach_validated_boundary(self):
        result=self.dnx(self.prepare_shell())
        self.assertEqual(result.returncode,91,result.stderr)
        self.assertTrue((self.root/'rootfs-validated').exists())
        self.assertEqual((self.root/'device_files'/self.package.name).read_bytes(),self.package.read_bytes())

    def test_dnx_fails_before_copy_without_trusted_pin(self):
        env=self.prepare_shell();del env['EXPECTED_KERNEL_SHA256'];result=self.dnx(env)
        self.assertNotEqual(result.returncode,91)
        self.assertFalse((self.root/'device_files').exists())
        self.assertFalse((self.root/'rootfs-validated').exists())
        self.assertFalse((self.root/'platform-checked').exists())

    def test_dnx_fails_before_copy_on_platform_archive_verification_failure(self):
        env=self.prepare_shell()
        env['MOCK_PLATFORM_EXIT']='52'
        result=self.dnx(env)
        self.assertEqual(result.returncode,52,result.stderr)
        self.assertTrue((self.root/'platform-checked').exists())
        self.assertFalse((self.root/'device_files').exists())
        self.assertFalse((self.root/'rootfs-validated').exists())

    def test_dnx_does_not_guess_first_archive(self):
        env=self.prepare_shell();(self.root/'kernel-output/linux-latte-cachyos-unrelated.pkg.tar.zst').write_bytes(b'decoy')
        result=self.dnx(env);self.assertEqual(result.returncode,91,result.stderr)

    def test_dnx_rejects_tamper_before_copy(self):
        env=self.prepare_shell();(self.root/'kernel-output'/self.package.name).write_bytes(b'changed')
        result=self.dnx(env);self.assertNotEqual(result.returncode,91)
        self.assertFalse((self.root/'device_files').exists())

    def test_rootfs_rejects_changed_copy_before_nbd(self):
        env=self.prepare_shell();env.update(KERNEL_PACKAGE=str(self.package),KERNEL_ARTIFACT_MANIFEST=str(self.manifest))
        self.package.write_bytes(b'changed')
        result=subprocess.run(['bash','build_rootfs.sh'],cwd=self.root,env=env,capture_output=True,text=True)
        self.assertNotEqual(result.returncode,91);self.assertFalse((self.root/'rootfs-validated').exists())

    def test_rootfs_rejects_conflicting_base_before_nbd(self):
        env=self.prepare_shell();env.update(KERNEL_PACKAGE=str(self.package),KERNEL_ARTIFACT_MANIFEST=str(self.manifest),KERNEL_PKGBASE='linux-latte-integrated')
        result=subprocess.run(['bash','build_rootfs.sh'],cwd=self.root,env=env,capture_output=True,text=True)
        self.assertNotEqual(result.returncode,91);self.assertFalse((self.root/'rootfs-validated').exists())


if __name__ == '__main__':
    unittest.main()
