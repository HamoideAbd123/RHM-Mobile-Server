"""Android-only merge for Memory and Conversations schema branches.

The upstream Core merge also depends on the device-agent branch. Android does
not ship device pairing in this slice, so this merge intentionally joins only
the two schema branches required by the local runtime.
"""
revision = "0003_android_conversation_merge"
down_revision = ("0002_memory_quality", "0002_conversations_preferences")
branch_labels = None
depends_on = None


def upgrade():
    pass


def downgrade():
    pass
