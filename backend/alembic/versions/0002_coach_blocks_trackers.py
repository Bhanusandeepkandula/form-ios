"""coach reply blocks, water and exercise in daily summaries

Revision ID: 0002
Revises: 0001
Create Date: 2026-11-29 12:00:00
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision: str = '0002'
down_revision: Union[str, None] = '0001'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table('agent_messages', schema=None) as batch_op:
        batch_op.add_column(sa.Column('blocks', sa.JSON().with_variant(postgresql.JSONB(), 'postgresql'), nullable=False,
                                      server_default='[]'))
    with op.batch_alter_table('daily_summaries', schema=None) as batch_op:
        batch_op.add_column(sa.Column('water_ml', sa.Float(), nullable=True))
        batch_op.add_column(sa.Column('exercise_minutes', sa.Integer(), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table('daily_summaries', schema=None) as batch_op:
        batch_op.drop_column('exercise_minutes')
        batch_op.drop_column('water_ml')
    with op.batch_alter_table('agent_messages', schema=None) as batch_op:
        batch_op.drop_column('blocks')
