//! Tells about newer versions of this app, and installs one when asked to.

use super::*;
use crate::i18n::{fill, tr};
use crate::sources::update::{self, News, State as Found, Version};
use crate::views::menu::{End, Pick, Row};
use crate::views::update::UpdateView;

const DAY: Duration = Duration::from_secs(24 * 3600);

#[derive(Default)]
pub(super) struct Updates {
    pub state: Found,
    /// When to look next. Nothing yet means at the first chance.
    next: Option<Instant>,
}

impl App {
    /// Never here: HyprAzur updates the island with itself, and what GitHub has
    /// is another program, which would replace this one.
    pub(super) fn look_for_updates(&mut self) -> Result<()> {
        Ok(())
    }

    /// Shows the card for a new version, once a day at most.
    fn mention(&mut self) -> Result<()> {
        let Found::Found(version) = self.updates.state else { return Ok(()) };
        // Nobody would see it, or they are in the middle of the settings.
        if self.unseen() || self.settings.is_some() || !update::due(version, ai::now()) {
            return Ok(());
        }
        self.alert(Kind::Update)
    }

    /// The card is on screen.
    pub(super) fn mentioned(&self) {
        if let Some(version) = self.updates.state.offers() {
            update::told(version, ai::now());
        }
    }

    pub(super) fn update_news(&mut self, news: News) -> Result<()> {
        match news {
            News::Newest(newest) => {
                let asked = self.updates.state == Found::Asking;
                if newest.is_some() {
                    self.updates.next = Some(Instant::now() + DAY);
                }
                self.update_state(self.updates.state.hear(newest, Version::own()))?;
                if asked {
                    // They are looking at the answer.
                    self.mentioned();
                    return Ok(());
                }
                self.mention()
            }
            News::Failed => {
                if let Found::Loading(version) = self.updates.state {
                    self.update_state(Found::Failed(version))?;
                    return self.alert(Kind::Update);
                }
                Ok(())
            }
            // The new one waits for this one to be gone.
            News::Installed => {
                os::quit();
                Ok(())
            }
        }
    }

    fn update_state(&mut self, state: Found) -> Result<()> {
        if state == self.updates.state {
            return Ok(());
        }
        self.updates.state = state;
        if let Some(view) = &mut self.views.update {
            view.set(&self.ui, state)?;
        } else if state.offers().is_some() {
            self.views.update = Some(UpdateView::new(&self.ui, &self.main, state, update::installed())?);
        }
        if self.state.view() == View::Expanded(Kind::Menu) && self.views.menu.as_ref().is_some_and(|m| m.page == Page::Main) {
            self.fill_menu(Page::Main, None)?;
        }
        self.fill_settings(Some(Page::General), None)?;
        self.shown = None;
        self.refresh()
    }

    /// The user clicked "Update", or what stands in its place.
    pub(super) fn update_now(&mut self) -> Result<()> {
        match self.updates.state {
            Found::Found(version) if update::installed() => {
                update::install(version);
                self.update_state(Found::Loading(version))
            }
            Found::Found(_) | Found::Failed(_) => {
                launch::web(update::PAGE);
                self.leave_update()
            }
            Found::Loading(_) | Found::Asking => Ok(()),
            _ => {
                update::look();
                self.update_state(Found::Asking)
            }
        }
    }

    /// Puts the card away. It comes back tomorrow.
    pub(super) fn leave_update(&mut self) -> Result<()> {
        if self.state.view() == View::Expanded(Kind::Update) { self.end_alert() } else { Ok(()) }
    }

    /// In the quick menu, only when there is something to get.
    pub(super) fn update_row(&self) -> Option<Row> {
        let version = self.updates.state.offers()?;
        Some(Row::new(&fill(tr("Update to {}"), &[("", &version)]), End::More, Pick::Update))
    }

    /// The version in the settings.
    pub(super) fn version_row(&self) -> Row {
        let mut row = Row::new(&fill(tr("Version {}"), &[("", &Version::own())]), End::Nothing, Pick::Update)
            .note(tr("Skylight for Hyprland. Updated with HyprAzur").into());
        row.pick = None;
        row
    }
}
