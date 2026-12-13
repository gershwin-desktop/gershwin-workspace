#!/usr/bin/env python3
"""
Interactive Test Suite - Search

File > Find shows a search bar in the front folder window:
- the window is named after the search while it shows one
- typing in the search field searches
- closing the window ends the search
"""

import sys
import os
import time

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'python'))

from uitest import WorkspaceTestClient, run_tests
from user_input import UserInput

# Initialize
client = WorkspaceTestClient()
user = UserInput()


def activate_workspace():
    """Ensure Workspace is focused."""
    try:
        user.focus_window_by_name("Workspace")
        time.sleep(0.3)
    except Exception:
        pass


def search_window_title():
    """The title of a window showing a search, or None."""
    for title in client.get_window_titles():
        if title.startswith('Searching'):
            return title
    return None


def ensure_search():
    """Show the search bar in a folder window."""
    activate_workspace()
    if search_window_title() is None:
        user.cmd('f')
        time.sleep(0.8)
    return search_window_title()


def end_search():
    """Close the window showing a search, if any."""
    title = search_window_title()
    if title is not None:
        user.focus_window_by_name(title)
        time.sleep(0.2)
        user.cmd('w')
        time.sleep(0.5)


# ============== Menu Tests ==============

def test_find_menu_enabled():
    """Find menu item is enabled."""
    return client.is_menu_item_enabled('File', 'Find')


def test_find_shortcut():
    """Find has Cmd+F shortcut."""
    item = client.get_menu_item('File', 'Find')
    return 'Cmd+F' in item.get('shortcut', '')


# ============== Search Bar Tests ==============

def test_find_shows_search_bar():
    """Cmd+F names the front folder window after the search."""
    end_search()
    return ensure_search() is not None


def test_search_has_field():
    """The window has a text field to type in."""
    ensure_search()
    return client.count_elements_by_class('NSTextField') > 0


def test_type_search():
    """Typing a term keeps the window searching."""
    title = ensure_search()
    if title is None:
        return False
    user.focus_window_by_name(title)
    time.sleep(0.3)
    user.type_text('Applications')
    time.sleep(1.0)
    return search_window_title() is not None


def test_close_ends_search():
    """Cmd+W closes the window and its search."""
    ensure_search()
    end_search()
    return search_window_title() is None


# ============== Test Suite ==============

tests = [
    ("Find menu enabled", test_find_menu_enabled),
    ("Find has Cmd+F shortcut", test_find_shortcut),
    ("Find shows the search bar", test_find_shows_search_bar),
    ("Search has a text field", test_search_has_field),
    ("Type a search", test_type_search),
    ("Closing the window ends the search", test_close_ends_search),
]

if __name__ == "__main__":
    print("\n" + "="*60)
    print("INTERACTIVE SEARCH TESTS")
    print("Tests search in folder windows")
    print("="*60 + "\n")

    result = run_tests(*tests)

    # Cleanup
    end_search()

    exit(result)
