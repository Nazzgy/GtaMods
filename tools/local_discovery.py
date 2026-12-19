"""List active mod projects without building or running their code."""
from pathlib import Path

import gtamods as gm
from local_package import _check_name
from local_profiles import child, plain


def discover(root: Path) -> list[str]:
    """Validate every directory under mods/ and return its short CLI ID."""
    mods = plain(child(root.absolute(), "mods"))
    names = []
    seen = set()
    for project in sorted(mods.iterdir(), key=lambda p: p.name.casefold()):
        if not plain(project).is_dir():
            continue
        name = project.name
        try:
            _check_name(name)
            gm.require(name.casefold() not in seen, "Duplicate project name on Windows")
            for entry in project.iterdir():
                if entry.name.casefold() == "native":
                    plain(entry)
            gm.validate_project(project)
        except (OSError, ValueError) as err:
            raise ValueError(f"Invalid project mods/{name}: {err}") from err
        names.append(name)
        seen.add(name.casefold())
    return names
