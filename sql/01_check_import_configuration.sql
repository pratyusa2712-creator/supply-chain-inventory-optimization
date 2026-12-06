USE supply_chain_optimization;
SELECT VERSION() AS mysql_version;
SHOW VARIABLES LIKE 'local_infile';
SHOW VARIABLES LIKE 'secure_file_priv';
SHOW VARIABLES LIKE 'max_allowed_packet';

-- Enable local file imports on the server
SET GLOBAL local_infile = 1;

-- Verify the change
SHOW GLOBAL VARIABLES LIKE 'local_infile';


