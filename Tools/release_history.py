"""Group consecutive commits into reviewed GitHub comparison links."""
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, text=True).strip()


def commit_links(repo, sha, header):
    previous, *groups = header.strip().splitlines()
    previous = previous.removeprefix('Previous commit ')
    if not re.fullmatch('[0-9a-f]{40}', previous) or not re.fullmatch('[0-9a-f]{40}', sha):
        raise ValueError('Expected full release commit IDs')
    if not groups or not groups[-1].startswith('- HEAD '):
        raise ValueError('End the last commit group at HEAD')

    version = git('show', previous + ':VERSION')
    start = previous
    total = 0
    links = []
    for i, line in enumerate(groups):
        match = re.fullmatch(r'- (HEAD|[0-9a-f]{40}) (.+)', line)
        if not match or (match[1] == 'HEAD' and i != len(groups) - 1):
            raise ValueError('Expected an ending commit and a topic for each group')
        end = sha if match[1] == 'HEAD' else match[1]
        if start == end or git('merge-base', start, end) != start:
            raise ValueError('Commit groups must advance along the release history')
        count = int(git('rev-list', '--count', f'{start}..{end}'))
        target = f'commit/{end}' if count == 1 else f'compare/{start}...{end}'
        links.append(f'- [{match[2]}]({repo}/{target}) ({count})')
        total += count
        start = end

    title = f'{total} {"commit" if total == 1 else "commits"} since {version}'
    compare = f'[Compare all changes]({repo}/compare/{previous}...{sha})'
    return title, '\n'.join(links) + '\n\n' + compare
