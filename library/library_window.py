"""Bilingual Tk interface for the optional local clip library."""

import locale
import os
import sqlite3
import tkinter as tk
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tkinter import filedialog, messagebox, ttk

from replay_library import Library, Refused, STATE_NAME, VERSION, filtered

BASE = Path(__file__).resolve().parent
PAGE = 250
NAVY = "#122641"
BLUE = "#185fc5"
INK = "#173351"
SLATE = "#51677f"
BG = "#f2f5fa"

TEXT = {
    "title": ("Biblioteca", "Library"),
    "choose": ("Elegir biblioteca", "Choose library"),
    "refresh": ("Actualizar", "Refresh"),
    "link": ("Estado de OBS…", "OBS state…"),
    "select": ("Elige la carpeta que contiene tus grabaciones", "Choose your recordings folder"),
    "start": ("Organiza tus clips anteriores", "Organize older clips"),
    "intro": ("Busca por juego o fecha y revisa cada destino antes de mover archivos.",
              "Search by game or date and review each destination before moving files."),
    "connect": ("Solo lectura. Elige el archivo de estado de ReplayRoute para mover clips.",
                "Read-only. Select the ReplayRoute state file to move clips."),
    "state": ("Solo lectura. No se pudo comprobar el estado de ReplayRoute.",
              "Read-only. Unable to verify ReplayRoute state."),
    "intent": ("Solo lectura. ReplayRoute tiene un movimiento pendiente. Revisa la cola en OBS.",
               "Read-only. ReplayRoute has a pending move. Check the queue in OBS."),
    "state_changed": ("El estado cambió. Cierra OBS y vuelve a revisar los destinos.",
                      "State changed. Close OBS and review the destinations again."),
    "tracked": ("OBS tiene una referencia a esta ruta.", "OBS has a reference to this path."),
    "local": ("Elige una carpeta local del mismo volumen, sin enlaces.",
              "Choose a local folder on the same volume without links."),
    "changed": ("El clip cambió o su identidad no se puede verificar.",
                "The clip changed or its identity could not be verified."),
    "occupied": ("Hay un archivo en el destino.", "The destination is occupied."),
    "folder": ("Escribe un único nombre de carpeta válido.", "Enter a valid single folder name."),
    "scanning": ("Leyendo la biblioteca…", "Reading library…"),
    "processing": ("Comprobando los archivos…", "Checking files…"),
    "stats": ("Clips visibles", "Visible clips"),
    "games": ("Juegos", "Games"),
    "space": ("Espacio ocupado", "Disk usage"),
    "unclassified": ("Sin clasificar", "Unclassified"),
    "organized": ("Clasificado", "Organized"),
    "protected": ("Protegido", "Protected"),
    "protected_count": ("Protegidos", "Protected"),
    "all": ("Todos", "All"),
    "query": ("Buscar por nombre o juego", "Search by name or game"),
    "game": ("Juego", "Game"),
    "date": ("Fecha (AAAA-MM-DD)", "Date (YYYY-MM-DD)"),
    "status": ("Estado", "Status"),
    "clear": ("Limpiar filtros", "Clear filters"),
    "name": ("Nombre", "Name"),
    "modified": ("Modificado", "Modified"),
    "size": ("Tamaño", "Size"),
    "empty": ("No se encontraron clips", "No clips found"),
    "hint": ("Usa Ctrl o Mayús para elegir varios clips de esta página.",
             "Use Ctrl or Shift to select several clips on this page."),
    "selected": ("{} seleccionados", "{} selected"),
    "skipped": ("{} omitidos", "{} skipped"),
    "open": ("Ver carpeta", "Show folder"),
    "undo": ("Deshacer lote", "Undo batch"),
    "target": ("Carpeta de destino", "Destination folder"),
    "month": ("Agrupar por mes", "Group by month"),
    "preview": ("Vista previa", "Preview"),
    "same": ("No hay cambios. Los clips ya están en su destino o están protegidos.",
             "No changes. Clips are already in place or protected."),
    "no_undo": ("No hay lotes para deshacer en esta biblioteca.",
                "No batches to undo in this library."),
    "from": ("Ruta actual", "Current path"),
    "to": ("Nueva ruta", "New path"),
    "move": ("Mover {} clips", "Move {} clips"),
    "restore": ("Restaurar {} clips", "Restore {} clips"),
    "confirm": ("Cierra OBS antes de continuar. Los clips protegidos se quedan donde están.",
                "Close OBS before continuing. Protected clips stay in place."),
    "cancel": ("Cancelar", "Cancel"),
    "done": ("Se movieron {} archivos.", "Moved {} files."),
    "partial": ("El lote se detuvo. Puedes deshacer los movimientos que se completaron.",
                "Batch stopped. You can undo the moves that completed."),
}


def format_size(size):
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if size < 1024 or unit == "TB":
            return f"{size:.0f} B" if unit == "B" else f"{size:.1f} {unit}"
        size /= 1024


def configure_theme(root):
    root.configure(bg=BG)
    root.option_add("*Font", ("Segoe UI", 10))
    style = ttk.Style(root)
    style.theme_use("clam")
    style.configure(".", background=BG, foreground=INK, font=("Segoe UI", 10))
    style.configure("TButton", padding=(12, 8), borderwidth=0, background="#dfe8f5")
    style.map("TButton", background=[("active", "#cddcf0")])
    style.configure("Primary.TButton", background=BLUE, foreground="white",
                    font=("Segoe UI Semibold", 10))
    style.map("Primary.TButton", background=[("disabled", "#dfe8f5"), ("active", "#134b9c")])
    style.configure("Nav.TButton", background="#244465", foreground="white")
    style.map("Nav.TButton", background=[("active", "#365b84")])
    style.configure("TEntry", padding=6, fieldbackground="white")
    style.configure("TCombobox", padding=6, fieldbackground="white")
    style.map("TCombobox", fieldbackground=[("readonly", "white")])
    style.configure("Treeview", rowheight=32, background="white", fieldbackground="white",
                    borderwidth=0, foreground=INK)
    style.configure("Treeview.Heading", font=("Segoe UI Semibold", 10), padding=(6, 8),
                    background="#e4ebf5", foreground=INK, relief="flat")
    style.map("Treeview", background=[("selected", "#d2e6ff")], foreground=[("selected", NAVY)])


def label(parent, text, size=10, color=SLATE, bg=BG, bold=False, **kw):
    return tk.Label(parent, text=text, font=("Segoe UI Semibold" if bold else "Segoe UI", size),
                    bg=bg, fg=color, anchor="w", **kw)


def table(parent, columns):
    area = tk.Frame(parent, bg="white")
    area.pack(fill="both", expand=True)
    tree = ttk.Treeview(area, columns=columns, show="headings", selectmode="extended", height=5)
    scroll = ttk.Scrollbar(area, command=tree.yview)
    tree.configure(yscrollcommand=scroll.set)
    scroll.pack(side="right", fill="y")
    tree.pack(expand=True, fill="both")
    return tree


class Window:
    def __init__(self, root):
        self.root = root
        self.executor = ThreadPoolExecutor(max_workers=1)
        self.busy = False
        self.library = self.scan = None
        self.state = next((folder / STATE_NAME for folder in (BASE.parent, BASE)
                           if (folder / STATE_NAME).is_file()), None)
        self.language = 0 if (locale.getlocale()[0] or "").lower().startswith(("es", "spanish")) else 1
        self.page = 0
        self.order, self.reverse = "modified", True
        self.query, self.date = tk.StringVar(root), tk.StringVar(root)
        self.destination, self.month = tk.StringVar(root), tk.BooleanVar(root)
        self.statuses = ("all", "unclassified", "organized", "protected")
        self.games = []
        self.matches = []
        configure_theme(root)
        root.minsize(950, 610)
        root.geometry(f"{min(root.winfo_screenwidth()-48, 1160)}x{min(root.winfo_screenheight()-100, 770)}")
        root.protocol("WM_DELETE_WINDOW", self.close)
        self.logo = None
        try:
            icon = tk.PhotoImage(file=BASE.parent / "docs" / "brand" / "replayroute-icon.png")
            root.iconphoto(True, icon)
            self.logo = icon.subsample(max(1, icon.width() // 38))
        except tk.TclError:
            pass
        self.build()
        for var in (self.query, self.date):
            var.trace_add("write", lambda *_: self.filter())

    def t(self, key):
        return TEXT[key][self.language]

    def close(self):
        if not self.busy:
            self.executor.shutdown(wait=False)
            self.root.destroy()

    def build(self):
        for widget in self.root.winfo_children():
            widget.destroy()
        self.root.title(f"ReplayRoute   ·   {self.t('title')}   {VERSION}")
        header = tk.Frame(self.root, bg=NAVY, padx=22, pady=13)
        header.pack(fill="x")
        if self.logo:
            tk.Label(header, image=self.logo, bg=NAVY).pack(side="left", padx=(0, 10))
        label(header, "ReplayRoute", 16, "white", NAVY, True).pack(side="left")
        label(header, f"  /  {self.t('title')}   {VERSION}", 11, "#a9c5e4", NAVY).pack(side="left")
        for title, action in (("EN" if not self.language else "ES", self.toggle),
                              (self.t("link"), self.link), (self.t("refresh"), self.refresh),
                              (self.t("choose"), self.choose)):
            ttk.Button(header, text=title, command=action, style="Nav.TButton").pack(side="right", padx=3)
        self.path = label(self.root, "", 10, INK, bold=True)
        self.path.pack(fill="x", padx=22, pady=(10, 0))
        self.note = label(self.root, "", 9)
        self.note.pack(fill="x", padx=22, pady=(0, 10))

        summary = tk.Frame(self.root, bg="white", padx=16, pady=10)
        summary.pack(fill="x", padx=22)
        self.values = []
        for key in ("stats", "games", "space", "unclassified", "protected_count"):
            block = tk.Frame(summary, bg="white")
            block.pack(side="left", fill="x", expand=True)
            label(block, self.t(key), 9, bg="white").pack(anchor="w")
            number = label(block, "—", 16, INK, "white", True)
            number.pack(anchor="w")
            self.values.append(number)

        filters = tk.Frame(self.root, bg=BG)
        filters.pack(fill="x", padx=22, pady=12)
        self.game = ttk.Combobox(filters, state="readonly", width=21)
        self.status = ttk.Combobox(filters, state="readonly", width=16,
                                   values=[self.t(k) for k in self.statuses])
        self.status.current(0)
        for combo in (self.game, self.status):
            combo.bind("<<ComboboxSelected>>", lambda _: self.filter())
        fields = [("query", ttk.Entry(filters, textvariable=self.query, width=22)),
                  ("game", self.game), ("date", ttk.Entry(filters, textvariable=self.date, width=16)),
                  ("status", self.status)]
        for index, (key, control) in enumerate(fields):
            label(filters, self.t(key), 9).grid(row=0, column=index, sticky="w", pady=(0, 3))
            control.grid(row=1, column=index, sticky="ew", padx=(0, 10))
        filters.columnconfigure(0, weight=1)
        ttk.Button(filters, text=self.t("clear"), command=self.clear).grid(row=1, column=4)

        actions = tk.Frame(self.root, bg=BG)
        actions.pack(side="bottom", fill="x", padx=22, pady=(4, 17))
        self.open_button = ttk.Button(actions, text=self.t("open"), command=self.show_folder)
        self.open_button.grid(row=1, column=0, padx=(0, 8))
        self.undo_button = ttk.Button(actions, text=self.t("undo"), command=lambda: self.preview(True))
        self.undo_button.grid(row=1, column=1, padx=(0, 18))
        label(actions, self.t("target"), 9).grid(row=0, column=2, sticky="w", pady=(0, 3))
        self.target = ttk.Combobox(actions, textvariable=self.destination)
        self.target.grid(row=1, column=2, sticky="ew")
        actions.columnconfigure(2, weight=1)
        ttk.Checkbutton(actions, text=self.t("month"), variable=self.month).grid(row=1, column=3, padx=12)
        self.preview_button = ttk.Button(actions, text=self.t("preview"), style="Primary.TButton",
                                         command=self.preview)
        self.preview_button.grid(row=1, column=4)
        footer = tk.Frame(self.root, bg=BG)
        footer.pack(side="bottom", fill="x", padx=22, pady=(8, 0))
        self.next = ttk.Button(footer, text="›", command=lambda: self.turn(1), width=3)
        self.next.pack(side="right")
        self.counter = label(footer, "")
        self.counter.pack(side="right", padx=8)
        self.prev = ttk.Button(footer, text="‹", command=lambda: self.turn(-1), width=3)
        self.prev.pack(side="right")
        self.selection = label(footer, "", 9)
        self.selection.pack(side="left", fill="x", expand=True)
        content = tk.Frame(self.root, bg="white")
        content.pack(fill="both", expand=True, padx=22)
        columns = {"name": 305, "game": 170, "status": 130, "modified": 155, "size": 100}
        self.tree = table(content, tuple(columns))
        for key, width in columns.items():
            self.tree.heading(key, anchor="w", command=lambda k=key: self.sort(k))
            self.tree.column(key, width=width, anchor="w", stretch=key in ("name", "game"))
        self.tree.tag_configure("unclassified", foreground="#965309")
        self.tree.tag_configure("protected", foreground="#6e7c91")
        self.tree.bind("<<TreeviewSelect>>", self.selected)
        self.tree.bind("<Double-1>", lambda _: self.show_folder())
        self.empty = tk.Frame(content, bg="white")
        label(self.empty, self.t("start" if self.scan is None else "empty"), 14, INK, "white",
              True).pack()
        if self.scan is None:
            label(self.empty, self.t("intro"), bg="white").pack(pady=(3, 12))
            ttk.Button(self.empty, text=self.t("choose"), style="Primary.TButton", command=self.choose).pack()
        self.display()

    def toggle(self):
        if not self.busy:
            self.language = 1 - self.language
            self.build()

    def choose(self):
        if not self.busy:
            path = filedialog.askdirectory(title=self.t("choose"), mustexist=True, parent=self.root)
            if path:
                self.load(Path(path), self.state)

    def link(self):
        if self.busy:
            return
        name = filedialog.askopenfilename(parent=self.root, title=STATE_NAME,
                                          filetypes=[("ReplayRoute", STATE_NAME)])
        if name:
            if self.library:
                self.load(self.library.root, Path(name))
            else:
                self.state = Path(name)
                self.display()

    def refresh(self):
        if self.library:
            self.load(self.library.root, self.state, self.library.history)
        else:
            self.choose()

    def load(self, path, state, history=None):
        def read():
            lib = Library(path, state, history)
            return lib, lib.scan()

        def completed(result):
            self.library, self.scan = result
            self.state = self.library.state
            self.build()

        self.work(read, completed, "scanning")

    def work(self, task, completed, text="processing", changed=False):
        """All filesystem work happens off the Tk event loop."""
        if self.busy:
            return
        self.busy = True
        self.note.configure(text=self.t(text), fg=BLUE)
        self.root.configure(cursor="watch")
        future = self.executor.submit(task)

        def poll():
            if not future.done():
                self.root.after(50, poll)
                return
            self.busy = False
            self.root.configure(cursor="")
            try:
                result = future.result()
            except (OSError, Refused, sqlite3.Error, ValueError) as exc:
                self.error(exc, changed)
                if changed:
                    self.refresh()
                else:
                    self.update_note()
            else:
                completed(result)

        self.root.after(40, poll)

    def error(self, exc, changed=False):
        msg = f"{self.t(exc.key)}\n{exc.path}" if isinstance(exc, Refused) else str(exc)
        if changed:
            msg += "\n\n" + self.t("partial")
        messagebox.showwarning("ReplayRoute", msg.strip(), parent=self.root)

    def update_note(self):
        self.path.configure(text=str(self.library.root) if self.library else self.t("select"))
        error = self.scan.state_error if self.scan else None
        note = self.t(error.key) if error else (str(self.state) if self.state else self.t("connect"))
        if self.scan and self.scan.skipped:
            note += "    ·    " + self.t("skipped").format(self.scan.skipped)
        self.note.configure(text=note, fg="#905712" if error else SLATE)

    def display(self):
        self.update_note()
        self.games = sorted({c.game for c in self.scan.clips if c.game}, key=str.casefold) if self.scan else []
        self.game.configure(values=[self.t("all")] + self.games)
        self.game.current(0)
        self.target.configure(values=self.games)
        self.filter()

    def clear(self):
        self.query.set("")
        self.date.set("")
        self.status.current(0)
        self.game.current(0)
        self.filter()

    def filter(self):
        game = self.games[self.game.current() - 1] if self.game.current() > 0 else None
        status = self.statuses[self.status.current()] if self.status.current() > 0 else None
        self.matches = filtered(self.scan.clips if self.scan else [], self.query.get(), game,
                                self.date.get(), status)
        stats = [len(self.matches), len({c.game for c in self.matches if c.game}),
                 format_size(sum(c.size for c in self.matches)),
                 sum(c.status == "unclassified" for c in self.matches),
                 sum(c.status == "protected" for c in self.matches)]
        for control, value in zip(self.values, stats):
            control.configure(text=value if self.scan else "—")
        self.sort()

    def sort(self, column=None):
        if column:
            self.reverse = not self.reverse if column == self.order else column in ("size", "modified")
            self.order = column
        keys = {"name": lambda c: c.path.name.casefold(), "game": lambda c: c.game.casefold(),
                "modified": lambda c: c.signature[-1], "status": lambda c: self.t(c.status),
                "size": lambda c: c.size}
        for key in keys:
            arrow = ("  ↓" if self.reverse else "  ↑") if key == self.order else ""
            self.tree.heading(key, text=self.t(key) + arrow)
        self.matches.sort(key=keys[self.order], reverse=self.reverse)
        self.page = 0
        self.turn(0)

    def turn(self, delta):
        self.page += delta
        self.tree.delete(*self.tree.get_children())
        start = self.page * PAGE
        for i, c in enumerate(self.matches[start:start + PAGE], start):
            self.tree.insert("", "end", iid=str(i), values=(c.path.name, c.game or "—",
                             self.t(c.status), c.modified, format_size(c.size)), tags=(c.status,))
        pages = max(1, (len(self.matches) + PAGE - 1) // PAGE)
        self.counter.configure(text=f"{self.page+1}  /  {pages}")
        self.prev.configure(state="normal" if self.page else "disabled")
        self.next.configure(state="normal" if self.page+1 < pages else "disabled")
        if self.matches:
            self.empty.place_forget()
        else:
            self.empty.place(relx=0.5, rely=0.58, anchor="center")
        self.selected()

    def selected(self, _=None):
        clips = [self.matches[int(i)] for i in self.tree.selection()]
        text = self.t("hint")
        if len(clips) == 1:
            text = str(clips[0].path.relative_to(self.library.root))
        elif clips:
            text = self.t("selected").format(len(clips))
        self.selection.configure(text=text)
        enabled = self.scan and not self.scan.state_error
        self.open_button.configure(state="normal" if len(clips) == 1 else "disabled")
        self.undo_button.configure(state="normal" if enabled else "disabled")
        self.preview_button.configure(state="normal" if enabled and clips else "disabled")
        return clips

    def show_folder(self):
        clips = self.selected()
        if len(clips) == 1 and not self.busy:
            try:
                self.library.check_clip(clips[0].path, clips[0].signature)
                os.startfile(clips[0].path.parent)
            except (OSError, Refused) as exc:
                self.error(exc)

    def preview(self, undo=False):
        selection = self.selected()
        game, month = self.destination.get(), self.month.get()
        task = self.library.undo_plan if undo else lambda: self.library.plan(selection, game, month)

        def ready(plan):
            self.update_note()
            if not plan.moves:
                messagebox.showinfo("ReplayRoute", self.t("no_undo" if undo else "same"), parent=self.root)
            else:
                self.confirm(plan)

        self.work(task, ready)

    def confirm(self, plan):
        dialog = tk.Toplevel(self.root, bg=BG)
        dialog.title(self.t("preview"))
        dialog.geometry("850x450")
        dialog.transient(self.root)
        dialog.grab_set()
        dialog.bind("<Escape>", lambda _: dialog.destroy())
        action = self.t("restore" if plan.undo_batch else "move").format(len(plan.moves))
        label(dialog, action, 15, INK, bold=True).pack(anchor="w", padx=20, pady=(15, 0))
        label(dialog, self.t("confirm")).pack(anchor="w", padx=20, pady=(4, 12))
        footer = tk.Frame(dialog, bg=BG)
        footer.pack(fill="x", side="bottom", padx=20, pady=15)
        if plan.skipped:
            label(footer, self.t("skipped").format(plan.skipped)).pack(side="left")

        def confirmed():
            dialog.destroy()

            def done(_):
                messagebox.showinfo("ReplayRoute", self.t("done").format(len(plan.moves)), parent=self.root)
                self.refresh()

            self.work(lambda: self.library.commit(plan), done, changed=True)

        ttk.Button(footer, text=action, command=confirmed, style="Primary.TButton").pack(side="right")
        ttk.Button(footer, text=self.t("cancel"), command=dialog.destroy).pack(side="right", padx=8)
        content = tk.Frame(dialog, bg=BG)
        content.pack(fill="both", expand=True, padx=20)
        paths = table(content, ("from", "to"))
        for key in ("from", "to"):
            paths.heading(key, text=self.t(key), anchor="w")
            width = max(len(str(getattr(m, "source" if key == "from" else "target")
                                .relative_to(self.library.root))) for m in plan.moves)
            paths.column(key, width=360, minwidth=max(320, width * 10), stretch=True)
        horizontal = ttk.Scrollbar(content, orient="horizontal", command=paths.xview)
        horizontal.pack(fill="x")
        paths.configure(xscrollcommand=horizontal.set)
        for move in plan.moves:
            paths.insert("", "end", values=(str(move.source.relative_to(self.library.root)),
                                           str(move.target.relative_to(self.library.root))))


def run():
    root = tk.Tk()
    Window(root)
    root.mainloop()
